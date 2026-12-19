import type { CallableOptions } from 'firebase-functions/v2/https';

import { defineAdminEndpoint } from '../../core/admin-endpoint';
import { defineCallable } from '../../core/callable';
import type { Caller } from '../../core/caller';
import { displayNameFromEmail } from '../../core/display-name';
import { lazy } from '../../core/lazy';
import { database, fileStore } from '../../runtime';
import { templeNameProblem } from '../cards';
import { FirebaseAccounts } from './firebase-accounts';
import { PostgresTeamRepository } from './postgres-team.repository';
import { PostgresTempleRepository } from './postgres-temple.repository';
import type { TeamMember } from './team';
import { inviteInput, removeStaffInput, setRoleInput, teamInput } from './team.input';
import { TeamService } from './team.service';
import type { Temple } from './temple';
import { TempleAccess } from './temple-access';
import { addTempleInput, updateTempleInput, uploadLogoInput } from './temple-settings.input';
import {
  newTempleInput,
  templeAdminInput,
  templeFeaturesInput,
  templeLogoInput,
} from './temples.input';
import { type TempleListing, TempleService } from './temples.service';

export type { TempleAccess } from './temple-access';

const repository = lazy(async () => new PostgresTempleRepository(await database()));

/** Who may do what, on the deployed database. Every feature asks this one. */
export const templeAccess = lazy(async () => new TempleAccess(await repository()));

const service = lazy(
  async () =>
    new TempleService(
      await repository(),
      await templeAccess(),
      await fileStore(),
      new FirebaseAccounts(),
      templeNameProblem,
    ),
);

const teams = lazy(
  async () =>
    new TeamService(
      await templeAccess(),
      new PostgresTeamRepository(await database()),
      new FirebaseAccounts(),
    ),
);

// Checking a name against the standard card loads its fonts; a logo is redrawn.
const heavy: CallableOptions = { memory: '512MiB' };

/** A temple someone works at, as the app shows it. */
const listed = ({ temple, role, logo }: TempleListing) => ({
  id: temple.id,
  name: temple.name,
  nameBo: temple.nameBo,
  description: temple.description,
  address: temple.address,
  charityRegistration: temple.charityRegistration,
  signatory: temple.signatory,
  accent: temple.accent,
  role,
  logo: logo ? Buffer.from(logo).toString('base64') : null,
  features: temple.features,
});

/** Someone on a team, as the app shows them to `caller`. */
const teamMember = (caller: Caller, member: TeamMember) => ({
  email: member.email,
  // Until they sign in, what their address suggests.
  name: member.name ?? displayNameFromEmail(member.email),
  role: member.role,
  pending: member.pending,
  you: member.email === caller.email,
});

/** A temple as the operator's terminal shows it. */
const registered = (temple: Temple) => ({
  id: temple.id,
  name: temple.name,
  description: temple.description,
  timeZone: temple.timeZone,
  cardTemplate: temple.cardTemplate,
  membership: temple.membershipTerm,
  hasLogo: temple.logoKey !== null,
  features: temple.features,
});

/** `temples-create`: registers a temple. For the operator, not the app. */
export const create = defineAdminEndpoint({
  // Checking the name against the standard card loads its fonts.
  options: { memory: '512MiB' },
  input: newTempleInput,
  handler: async (input) => {
    const temples = await service();
    return { temple: registered(await temples.create(input)) };
  },
});

/** `temples-setLogo`: stores the image sent as the body as the temple's logo. */
export const setLogo = defineAdminEndpoint({
  options: { memory: '512MiB' },
  input: templeLogoInput,
  read: (request) => ({ templeId: request.query.templeId, logo: request.rawBody }),
  handler: async ({ templeId, logo }) => {
    const temples = await service();
    return { temple: registered(await temples.setLogo(templeId, logo)) };
  },
});

/** `temples-setFeatures`: the tabs and Home cards the temple's app shows. */
export const setFeatures = defineAdminEndpoint({
  input: templeFeaturesInput,
  handler: async ({ templeId, features }) => {
    const temples = await service();
    return { temple: registered(await temples.setFeatures(templeId, features)) };
  },
});

/** `temples-addAdmin`: assigns a temple to the person who will run it. */
export const addAdmin = defineAdminEndpoint({
  input: templeAdminInput,
  handler: async ({ templeId, email }) => {
    const temples = await service();
    const temple = await temples.addAdmin(templeId, email);
    return { temple: registered(temple), email, role: 'admin' };
  },
});

/** `temples-list`: the temples the caller works at, for "Choose your temple". */
export const list = defineCallable({
  handler: async (caller) => {
    const temples = await service();
    const listings = await temples.templesOf(caller);
    return { temples: listings.map(listed) };
  },
});

/** `temples-add`: adds a temple for an admin, who runs it from then on. */
export const add = defineCallable({
  options: heavy,
  input: addTempleInput,
  handler: async (caller, input) => {
    const temples = await service();
    return { temple: listed(await temples.register(caller, input)) };
  },
});

/** `temples-update`: saves what its admin set in Temple settings. */
export const update = defineCallable({
  options: heavy,
  input: updateTempleInput,
  handler: async (caller, input) => {
    const temples = await service();
    return { temple: listed(await temples.update(caller, input)) };
  },
});

/** `temples-uploadLogo`: replaces the temple's logo with the picture its admin chose. */
export const uploadLogo = defineCallable({
  options: heavy,
  input: uploadLogoInput,
  handler: async (caller, { templeId, logo }) => {
    const temples = await service();
    const image = Buffer.from(logo, 'base64');
    return { temple: listed(await temples.uploadLogo(caller, templeId, image)) };
  },
});

/** `temples-team`: who is on the temple's team, for anyone on it. */
export const team = defineCallable({
  input: teamInput,
  handler: async (caller, input) => {
    const members = await (await teams()).list(caller, input?.templeId);
    return { team: members.map((member) => teamMember(caller, member)) };
  },
});

/** `temples-invite`: puts someone on the team, who may then sign in. */
export const invite = defineCallable({
  input: inviteInput,
  handler: async (caller, input) => {
    const member = await (await teams()).invite(caller, input);
    return { member: teamMember(caller, member) };
  },
});

/** `temples-setRole`: changes what someone on the team does. */
export const setRole = defineCallable({
  input: setRoleInput,
  handler: async (caller, input) => {
    const member = await (await teams()).setRole(caller, input);
    return { member: teamMember(caller, member) };
  },
});

/** `temples-removeStaff`: takes someone off the team. */
export const removeStaff = defineCallable({
  input: removeStaffInput,
  handler: async (caller, input) => {
    await (await teams()).remove(caller, input);
    return {};
  },
});
