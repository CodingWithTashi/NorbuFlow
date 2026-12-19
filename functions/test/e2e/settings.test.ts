import { randomUUID } from 'node:crypto';

import { beforeAll, describe, expect, it } from 'vitest';

import { accountsFor, call, operate, signInWithEmailLink } from '../support/emulators';
import { photo } from '../support/photos';

// What an admin does from the More tab: the temple's settings and logo, its
// team, and another temple. A temple and an admin of their own, since the
// other tests share the database.
const admin = 'ani.choedon@jangchub.example';
const desk = 'tashi.desk@jangchub.example';
const templeId = 'jangchub-choling';

describe('an admin runs their temple from the app', () => {
  let idToken: string;

  beforeAll(async () => {
    const created = await operate('temples-create', {
      name: 'Jangchub Choling',
      timeZone: 'America/Toronto',
    });
    expect(created.status, JSON.stringify(created.body)).toBe(200);
    const assigned = await operate('temples-addAdmin', { templeId, email: admin });
    expect(assigned.status, JSON.stringify(assigned.body)).toBe(200);
    idToken = await signInWithEmailLink(admin);
    await call('auth-startSession', null, idToken);
  });

  it('saves its settings, which its temple list then shows', async () => {
    const settings = {
      name: 'Jangchub Choling',
      nameBo: 'བྱང་ཆུབ་ཆོས་གླིང་།',
      description: 'Gelug tradition · Toronto',
      address: '412 Lansdowne Ave, Toronto ON M6H 3Y2',
      charityRegistration: '81942 7731 RR0001',
      signatory: 'Geshe Lobsang Tenzin',
      accent: 'saffron',
    };

    const saved = await call('temples-update', { templeId, ...settings }, idToken);
    const listed = await call('temples-list', null, idToken);

    expect(saved.status, JSON.stringify(saved.body)).toBe(200);
    expect(saved.body.result.temple).toEqual({
      id: templeId,
      ...settings,
      role: 'admin',
      logo: null,
      features: ['home.addMember', 'tab.members'],
    });
    expect(listed.body.result.temples).toEqual([saved.body.result.temple]);
  });

  it('names the field when a name cannot go on its card', async () => {
    const { status, body } = await call(
      'temples-update',
      { templeId, name: 'བྱང་ཆུབ་ཆོས་གླིང་།', accent: 'saffron' },
      idToken,
    );

    expect(status).toBe(400);
    expect(body.error.details.fields).toEqual({ name: 'templeNameUnsupported' });
  });

  it('takes a logo, and sends back the one it kept', async () => {
    const picture = (await photo(900, 900, 'png')).toString('base64');

    const { status, body } = await call('temples-uploadLogo', { templeId, logo: picture }, idToken);

    expect(status, JSON.stringify(body)).toBe(200);
    const logo = Buffer.from(body.result.temple.logo, 'base64');
    expect([...logo.subarray(1, 4)]).toEqual([0x50, 0x4e, 0x47]);
    const listed = await call('temples-list', null, idToken);
    expect(listed.body.result.temples[0].logo).toBe(body.result.temple.logo);

    const refused = await call('temples-uploadLogo', { templeId, logo: 'JVBERi0xLjQ=' }, idToken);
    expect(refused.status).toBe(400);
    expect(refused.body.error.details.fields).toEqual({ logo: 'photoUnreadable' });
  });

  it('invites someone, who may then sign in and sees what they do there', async () => {
    const before = await call('auth-checkEmail', { email: desk });
    expect(before.body.result).toEqual({ invited: false });

    const invited = await call(
      'temples-invite',
      { templeId, email: ' Tashi.Desk@Jangchub.example ', role: 'frontDesk' },
      idToken,
    );

    expect(invited.status, JSON.stringify(invited.body)).toBe(200);
    expect(invited.body.result.member).toEqual({
      email: desk,
      name: 'Tashi Desk',
      role: 'frontDesk',
      pending: true,
      you: false,
    });
    expect(await accountsFor(desk)).toHaveLength(1);
    expect((await call('auth-checkEmail', { email: desk })).body.result).toEqual({ invited: true });

    // Invited twice, they are on the team once.
    const again = await call('temples-invite', { templeId, email: desk, role: 'admin' }, idToken);
    expect(again.status).toBe(409);
    expect(again.body.error.details.reason).toBe('alreadyOnTeam');

    const theirs = await signInWithEmailLink(desk);
    await call('auth-startSession', null, theirs);
    const listed = await call('temples-list', null, theirs);
    expect(listed.body.result.temples).toMatchObject([{ id: templeId, role: 'frontDesk' }]);

    // Each sees the same team, with themselves marked.
    const team = await call('temples-team', { templeId }, theirs);
    expect(team.status, JSON.stringify(team.body)).toBe(200);
    expect(team.body.result.team).toEqual([
      { email: admin, name: 'Ani Choedon', role: 'admin', pending: false, you: false },
      { email: desk, name: 'Tashi Desk', role: 'frontDesk', pending: false, you: true },
    ]);
  });

  it('leaves the temple to its admin: the front desk may look, not change', async () => {
    const theirs = await signInWithEmailLink(desk);
    const refused = await Promise.all([
      call('temples-update', { templeId, name: 'Mine Now', accent: 'maroon' }, theirs),
      call('temples-uploadLogo', { templeId, logo: 'iVBORw0KGgo=' }, theirs),
      call('temples-invite', { templeId, email: 'friend@example.org', role: 'admin' }, theirs),
      call('temples-setRole', { templeId, email: desk, role: 'admin' }, theirs),
      call('temples-removeStaff', { templeId, email: admin }, theirs),
      call(
        'temples-add',
        { id: randomUUID(), name: 'Another', timeZone: 'America/Toronto' },
        theirs,
      ),
    ]);

    expect(refused.map((answer) => answer.status)).toEqual([403, 403, 403, 403, 403, 403]);
    expect(await accountsFor('friend@example.org')).toHaveLength(0);
  });

  it('changes what someone does, but never the admin’s own role', async () => {
    const changed = await call(
      'temples-setRole',
      { templeId, email: desk, role: 'coordinator' },
      idToken,
    );
    const own = await call('temples-setRole', { templeId, email: admin, role: 'member' }, idToken);

    expect(changed.status, JSON.stringify(changed.body)).toBe(200);
    expect(changed.body.result.member).toMatchObject({ email: desk, role: 'coordinator' });
    expect(own.status).toBe(403);
    expect(own.body.error.details.reason).toBe('ownRole');
  });

  it('takes someone off the team, who is turned away from then on', async () => {
    const theirs = await signInWithEmailLink(desk);

    const removed = await call('temples-removeStaff', { templeId, email: desk }, idToken);

    expect(removed.status, JSON.stringify(removed.body)).toBe(200);
    const team = await call('temples-team', { templeId }, idToken);
    expect(team.body.result.team).toHaveLength(1);
    // The session they still hold opens nothing.
    const listed = await call('temples-list', null, theirs);
    expect(listed.status).toBe(403);
    expect(listed.body.error.details.reason).toBe('notOnTeam');
    expect((await call('auth-checkEmail', { email: desk })).body.result).toEqual({
      invited: false,
    });
  });

  it('adds another temple, once however often it is asked, and runs both', async () => {
    const temple = {
      id: randomUUID(),
      name: 'Jangchub Choling Ottawa',
      description: 'Gelug tradition · Ottawa',
      timeZone: 'America/Toronto',
    };

    const added = await call('temples-add', temple, idToken);
    const again = await call('temples-add', temple, idToken);

    expect(added.status, JSON.stringify(added.body)).toBe(200);
    expect(added.body.result.temple).toMatchObject({
      id: 'jangchub-choling-ottawa',
      name: 'Jangchub Choling Ottawa',
      description: 'Gelug tradition · Ottawa',
      accent: 'maroon',
      role: 'admin',
      logo: null,
      features: ['home.addMember', 'tab.members'],
    });
    expect(again.body.result).toEqual(added.body.result);
    const listed = await call('temples-list', null, idToken);
    expect(listed.body.result.temples.map((listing: { id: string }) => listing.id)).toEqual([
      templeId,
      'jangchub-choling-ottawa',
    ]);
    // Working at two temples, a request must say which it is about.
    const unnamed = await call('temples-team', null, idToken);
    expect(unnamed.status).toBe(400);
    expect(unnamed.body.error.details.fields).toEqual({ templeId: 'templeRequired' });
    const team = await call('temples-team', { templeId: 'jangchub-choling-ottawa' }, idToken);
    expect(team.body.result.team).toMatchObject([{ email: admin, role: 'admin', you: true }]);
  });
});
