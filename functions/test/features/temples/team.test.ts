import { beforeEach, describe, expect, it } from 'vitest';

import type { Database } from '../../../src/core/database';
import { parseInput } from '../../../src/core/validation';
import { PostgresUserRepository } from '../../../src/features/auth/postgres-user.repository';
import type { Accounts } from '../../../src/features/temples/accounts';
import { PostgresTeamRepository } from '../../../src/features/temples/postgres-team.repository';
import { PostgresTempleRepository } from '../../../src/features/temples/postgres-temple.repository';
import {
  inviteInput,
  removeStaffInput,
  setRoleInput,
  teamInput,
} from '../../../src/features/temples/team.input';
import { TeamService } from '../../../src/features/temples/team.service';
import { TempleAccess } from '../../../src/features/temples/temple-access';
import { addToTeam, freshDatabase, loseling } from '../../support/database';

const dolma = { uid: 'uid-dolma', email: 'dolma@loseling.example' };
const karma = { uid: 'uid-karma', email: 'karma@loseling.example' };
const sonam = { uid: 'uid-sonam', email: 'sonam.w@loseling.example' };

/** Notes who was given an account, in place of Firebase Authentication. */
class RecordingAccounts implements Accounts {
  readonly ensured: string[] = [];

  async ensure(email: string): Promise<void> {
    this.ensured.push(email);
  }
}

describe('a temple’s team', () => {
  let database: Database;
  let accounts: RecordingAccounts;
  let access: TempleAccess;
  let team: TeamService;

  const rows = () =>
    database.query(
      `select email, role, invited_by from temple_staff where temple_id = $1 order by email`,
      [loseling],
    );

  /** As signing in does: from then on the person has a name. */
  const signIn = (person: { uid: string; email: string }, displayName: string) =>
    new PostgresUserRepository(database).ensure({
      id: person.uid,
      email: person.email,
      displayName,
    });

  beforeEach(async () => {
    database = await freshDatabase();
    accounts = new RecordingAccounts();
    access = new TempleAccess(new PostgresTempleRepository(database));
    team = new TeamService(access, new PostgresTeamRepository(database), accounts);
    await addToTeam(database, dolma.email, 'admin');
    await signIn(dolma, 'Dolma Tsering');
    return () => database.close();
  });

  describe('who is on it', () => {
    it('is everyone added, in the order they were, with a name once they have signed in', async () => {
      await team.invite(dolma, { email: sonam.email, role: 'frontDesk' });

      expect(await team.list(dolma, loseling)).toEqual([
        { email: dolma.email, role: 'admin', name: 'Dolma Tsering', pending: false },
        { email: sonam.email, role: 'frontDesk', name: null, pending: true },
      ]);

      await signIn(sonam, 'Sonam W');
      expect((await team.list(dolma, loseling))[1]).toEqual({
        email: sonam.email,
        role: 'frontDesk',
        name: 'Sonam W',
        pending: false,
      });
    });

    it('calls someone by their latest account’s name when the address had two', async () => {
      await database.query(
        `insert into users (id, email, display_name, last_sign_in_at)
         values ('uid-old', $1, 'Old Name', now() - interval '1 year')`,
        [dolma.email],
      );

      expect((await team.list(dolma, loseling))[0]?.name).toBe('Dolma Tsering');
    });

    it('may be seen by anyone on it, whatever they do', async () => {
      await addToTeam(database, sonam.email, 'volunteer');

      expect(await team.list(sonam, undefined)).toHaveLength(2);
    });

    it('is not shown to someone who is not on it', async () => {
      await expect(team.list(karma, loseling)).rejects.toMatchObject({
        kind: 'permissionDenied',
        details: { reason: 'notOnTeam' },
      });
    });

    it('is one temple’s only', async () => {
      await database.query(
        `insert into temples (id, name, time_zone, card_template, membership_term, membership_months)
         values ('drolma-ling', 'Drolma Ling', 'America/Vancouver', 'standard', 'rolling', 12)`,
      );
      await addToTeam(database, dolma.email, 'admin', 'drolma-ling');
      await addToTeam(database, karma.email, 'geshe', 'drolma-ling');

      expect((await team.list(dolma, loseling)).map((member) => member.email)).toEqual([
        dolma.email,
      ]);
      expect((await team.list(dolma, 'drolma-ling')).map((member) => member.email)).toEqual([
        dolma.email,
        karma.email,
      ]);
    });
  });

  describe('inviting someone', () => {
    it('puts them on the team, gives their address an account, and notes who asked', async () => {
      const invited = await team.invite(dolma, { email: sonam.email, role: 'frontDesk' });

      expect(invited).toEqual({ email: sonam.email, role: 'frontDesk', name: null, pending: true });
      expect(await rows()).toEqual([
        { email: dolma.email, role: 'admin', invited_by: null },
        { email: sonam.email, role: 'frontDesk', invited_by: dolma.email },
      ]);
      expect(accounts.ensured).toEqual([sonam.email]);
    });

    it('lets them sign in from then on', async () => {
      expect(await access.isOnATeam(sonam.email)).toBe(false);

      await team.invite(dolma, { email: sonam.email, role: 'frontDesk' });

      expect(await access.isOnATeam(sonam.email)).toBe(true);
      expect((await access.rolesOf(sonam)).map(({ role }) => role)).toEqual(['frontDesk']);
    });

    it('knows someone who has signed in before, at another temple, by their name', async () => {
      await signIn(sonam, 'Sonam Wangchuk');

      const invited = await team.invite(dolma, { email: sonam.email, role: 'accountant' });

      expect(invited).toMatchObject({ name: 'Sonam Wangchuk', pending: false });
    });

    it('says so when they are already on the team, and leaves their role alone', async () => {
      await team.invite(dolma, { email: sonam.email, role: 'frontDesk' });

      await expect(team.invite(dolma, { email: sonam.email, role: 'admin' })).rejects.toMatchObject(
        { kind: 'conflict', details: { reason: 'alreadyOnTeam' } },
      );
      expect((await rows())[1]).toMatchObject({ role: 'frontDesk' });
    });

    it('is for admins only, and gives no account when refused', async () => {
      await addToTeam(database, karma.email, 'accountant');

      await expect(
        team.invite(karma, { email: sonam.email, role: 'frontDesk' }),
      ).rejects.toMatchObject({ kind: 'permissionDenied' });
      expect(accounts.ensured).toEqual([]);
      expect(await rows()).toHaveLength(2);
    });
  });

  describe('changing what someone does', () => {
    beforeEach(async () => addToTeam(database, sonam.email, 'frontDesk'));

    it('saves their new role', async () => {
      const changed = await team.setRole(dolma, { email: sonam.email, role: 'coordinator' });

      expect(changed).toMatchObject({ email: sonam.email, role: 'coordinator' });
      expect((await access.rolesOf(sonam)).map(({ role }) => role)).toEqual(['coordinator']);
    });

    it('can make a second admin, who may then change the first', async () => {
      await team.setRole(dolma, { email: sonam.email, role: 'admin' });

      const changed = await team.setRole(sonam, { email: dolma.email, role: 'accountant' });

      expect(changed).toMatchObject({ email: dolma.email, role: 'accountant' });
    });

    it('is never done to oneself, so a temple always has an admin', async () => {
      await expect(
        team.setRole(dolma, { email: dolma.email, role: 'volunteer' }),
      ).rejects.toMatchObject({ kind: 'permissionDenied', details: { reason: 'ownRole' } });
      expect((await rows())[0]).toMatchObject({ email: dolma.email, role: 'admin' });
    });

    it('leaves one admin when two demote each other at the same moment', async () => {
      await team.setRole(dolma, { email: sonam.email, role: 'admin' });

      const outcomes = await Promise.allSettled([
        team.setRole(dolma, { email: sonam.email, role: 'volunteer' }),
        team.setRole(sonam, { email: dolma.email, role: 'volunteer' }),
      ]);

      expect(outcomes.map((outcome) => outcome.status).sort()).toEqual(['fulfilled', 'rejected']);
      const admins = (await rows()).filter((row) => (row as { role: string }).role === 'admin');
      expect(admins).toHaveLength(1);
    });

    it('needs them to be on the team', async () => {
      await expect(
        team.setRole(dolma, { email: karma.email, role: 'geshe' }),
      ).rejects.toMatchObject({ kind: 'notFound' });
    });

    it('is for admins only', async () => {
      await addToTeam(database, karma.email, 'accountant');

      await expect(
        team.setRole(karma, { email: sonam.email, role: 'admin' }),
      ).rejects.toMatchObject({ kind: 'permissionDenied' });
      expect((await access.rolesOf(sonam)).map(({ role }) => role)).toEqual(['frontDesk']);
    });
  });

  describe('removing someone', () => {
    beforeEach(async () => addToTeam(database, sonam.email, 'frontDesk'));

    it('takes them off the team, and turns them away from then on', async () => {
      await team.remove(dolma, { email: sonam.email });

      expect((await rows()).map((row) => (row as { email: string }).email)).toEqual([dolma.email]);
      await expect(access.rolesOf(sonam)).rejects.toMatchObject({
        kind: 'permissionDenied',
        details: { reason: 'notOnTeam' },
      });
      expect(await access.isOnATeam(sonam.email)).toBe(false);
    });

    it('asked again once they are gone, does nothing', async () => {
      await team.remove(dolma, { email: sonam.email });

      await expect(team.remove(dolma, { email: sonam.email })).resolves.toBeUndefined();
    });

    it('can be undone by inviting them again', async () => {
      await team.remove(dolma, { email: sonam.email });

      await team.invite(dolma, { email: sonam.email, role: 'frontDesk' });

      expect((await access.rolesOf(sonam)).map(({ role }) => role)).toEqual(['frontDesk']);
    });

    it('is never done to oneself', async () => {
      await expect(team.remove(dolma, { email: dolma.email })).rejects.toMatchObject({
        kind: 'permissionDenied',
        details: { reason: 'ownRole' },
      });
      expect(await rows()).toHaveLength(2);
    });

    it('is for admins only', async () => {
      await expect(team.remove(sonam, { email: dolma.email })).rejects.toMatchObject({
        kind: 'permissionDenied',
      });
      expect(await rows()).toHaveLength(2);
    });
  });
});

describe('what the team functions accept', () => {
  const said = (schema: Parameters<typeof parseInput>[0], data: unknown) => {
    try {
      parseInput(schema, data);
    } catch (error) {
      return (error as { details: { fields: object } }).details.fields;
    }
    return {};
  };

  it('asks for the team of one temple, or of the only one', () => {
    expect(parseInput(teamInput, { templeId: 'drolma-ling' })).toEqual({ templeId: 'drolma-ling' });
    expect(parseInput(teamInput, undefined)).toBeUndefined();
    expect(parseInput(teamInput, null)).toBeNull();
  });

  it('takes an email however it is typed, and a role by its name', () => {
    expect(
      parseInput(inviteInput, {
        templeId: 'drolma-ling',
        email: ' Sonam.W@Gmail.com ',
        role: 'frontDesk',
      }),
    ).toEqual({ templeId: 'drolma-ling', email: 'sonam.w@gmail.com', role: 'frontDesk' });
    expect(parseInput(setRoleInput, { email: 'sonam.w@gmail.com', role: 'admin' })).toEqual({
      email: 'sonam.w@gmail.com',
      role: 'admin',
    });
    expect(parseInput(removeStaffInput, { email: 'Sonam.W@gmail.com' })).toEqual({
      email: 'sonam.w@gmail.com',
    });
  });

  it('names what is wrong with an email, as the invite sheet shows it', () => {
    expect(said(inviteInput, { role: 'frontDesk' })).toEqual({ email: 'theirEmailRequired' });
    expect(said(inviteInput, { email: '  ', role: 'frontDesk' })).toEqual({
      email: 'theirEmailRequired',
    });
    expect(said(inviteInput, { email: 'sonam.w@', role: 'frontDesk' })).toEqual({
      email: 'emailIncomplete',
    });
    expect(said(removeStaffInput, { email: 'sonam.w' })).toEqual({ email: 'emailIncomplete' });
  });

  it('knows the roles there are', () => {
    expect(Object.keys(said(inviteInput, { email: 'sonam.w@gmail.com', role: 'owner' }))).toEqual([
      'role',
    ]);
    expect(Object.keys(said(setRoleInput, { email: 'sonam.w@gmail.com' }))).toEqual(['role']);
  });
});
