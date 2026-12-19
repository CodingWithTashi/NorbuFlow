import { randomUUID } from 'node:crypto';

import type { Caller } from '../../core/caller';
import { AppError } from '../../core/errors';
import type { FileStore } from '../../core/file-store';
import { type NameProblem, standardTemplate } from '../cards';
import type { Accounts } from './accounts';
import {
  defaultFeatures,
  type MembershipTerm,
  type Role,
  type Temple,
  type TempleDetails,
  type TempleFeature,
  type TempleRepository,
} from './temple';
import type { TempleAccess } from './temple-access';
import { prepareLogo } from './temple-logo';

/** A temple to register, as `temples.input.ts` leaves it: tidied, with its defaults. */
export interface NewTempleRequest {
  /** Left out, it is made from the name. */
  id?: string;
  name: string;
  description: string;
  timeZone: string;
  cardTemplate: string;
  membership: MembershipTerm;
  memberNumber: { next: number; prefix: string; minDigits: number };
}

/** A temple an admin adds from the app, as `temple-settings.input.ts` leaves it. */
export interface AddTempleRequest {
  /** Chosen by the app: sent again, it returns the temple it added the first time. */
  id: string;
  name: string;
  description: string;
  timeZone: string;
}

/** A temple's details as its admin wants them. */
export interface UpdateTempleRequest extends TempleDetails {
  templeId?: string;
}

/** A temple someone works at, as the app's temple list shows it. */
export interface TempleListing {
  temple: Temple;
  role: Role;
  /** A PNG, if the temple has a logo. */
  logo?: Uint8Array;
}

/** Registering temples and saying who runs them. No HTTP, no Firebase, no SQL. */
export class TempleService {
  constructor(
    private readonly temples: TempleRepository,
    private readonly access: TempleAccess,
    private readonly files: FileStore,
    private readonly accounts: Accounts,
    private readonly nameProblem: (
      template: string,
      name: string,
    ) => Promise<NameProblem | undefined>,
  ) {}

  /** Registers a temple. Its id is taken from its name unless one is sent. */
  async create(request: NewTempleRequest): Promise<Temple> {
    const id = request.id ?? idFromName(request.name);
    if (!id) throw AppError.invalid({ id: 'The name has no Latin letters. Send an "id" as well.' });

    const problem = await this.nameProblem(request.cardTemplate, request.name);
    if (problem === 'unsupported') {
      throw AppError.invalid({ name: 'The standard card prints Latin letters only.' });
    }
    if (problem === 'tooLong') {
      throw AppError.invalid({ name: 'Too long for the standard card, which has two lines.' });
    }

    const { next, prefix, minDigits } = request.memberNumber;
    const added = await this.temples.create({
      id,
      name: request.name,
      description: request.description,
      timeZone: request.timeZone,
      cardTemplate: request.cardTemplate,
      membershipTerm: request.membership,
      features: defaultFeatures,
      memberNumber: { next: String(next), prefix, minDigits },
    });
    if (!added) {
      // Sent twice, or two temples share a name: never a second temple by accident.
      const existing = await this.temples.find(id);
      throw AppError.conflict(
        `"${existing?.name}" already has the id "${id}". Send another "id" to register a different temple.`,
        'templeExists',
      );
    }
    return this.existing(id);
  }

  /**
   * Adds a temple for an admin, who runs it from then on. It prints the
   * standard card and starts where every temple does. Sent again with the
   * same id, it returns the temple it added the first time.
   */
  async register(caller: Caller, request: AddTempleRequest): Promise<TempleListing> {
    const roles = await this.access.rolesOf(caller);
    if (!roles.some(({ role }) => role === 'admin')) {
      throw AppError.permissionDenied(`${caller.email} runs no temple, so may not add one.`);
    }
    const made = await this.temples.findByRequest(request.id);
    if (made) return { temple: made, role: 'admin' };
    await this.checkName(standardTemplate, request.name);

    // Temples may share a name. The second gets an id of its own from the
    // request's, so the same request always asks for the same id.
    const fromName = idFromName(request.name) || 'temple';
    const ids = [fromName, `${fromName.slice(0, 51).replace(/-+$/, '')}-${request.id.slice(0, 8)}`];
    for (const id of ids) {
      const added = await this.temples.create({
        id,
        name: request.name,
        description: request.description,
        timeZone: request.timeZone,
        cardTemplate: standardTemplate,
        membershipTerm: { kind: 'rolling', months: 12 },
        features: defaultFeatures,
        memberNumber: { next: '1', prefix: '', minDigits: 0 },
        addedBy: { email: caller.email, requestId: request.id },
      });
      if (added) return { temple: await this.existing(id), role: 'admin' };
      // Not added: the id is in use, or the same request, sent twice at once, got there first.
      const twin = await this.temples.findByRequest(request.id);
      if (twin) return { temple: twin, role: 'admin' };
    }
    throw AppError.conflict(`A temple already has the id "${ids[1]}".`, 'templeExists');
  }

  /** Saves what a temple's admin set in Temple settings. */
  async update(caller: Caller, request: UpdateTempleRequest): Promise<TempleListing> {
    const { templeId, ...details } = request;
    const temple = await this.access.templeFor(caller, templeId, ['admin']);
    // Only a new name needs checking, and checking loads the card's fonts.
    if (details.name !== temple.name) await this.checkName(temple.cardTemplate, details.name);

    await this.temples.update(temple.id, details);
    const saved = { ...temple, ...details };
    return { temple: saved, role: 'admin', logo: await this.logoOf(saved) };
  }

  /** Replaces the temple's logo with the picture its admin chose. */
  async uploadLogo(
    caller: Caller,
    templeId: string | undefined,
    image: Uint8Array,
  ): Promise<TempleListing> {
    const temple = await this.access.templeFor(caller, templeId, ['admin']);
    const stored = await this.storeLogo(temple, image);
    if (!stored) throw AppError.invalid({ logo: 'photoUnreadable' });
    return { temple: stored.temple, role: 'admin', logo: stored.logo };
  }

  /** Replaces what the temple's app shows with `features`. */
  async setFeatures(templeId: string, features: TempleFeature[]): Promise<Temple> {
    const temple = await this.existing(templeId);
    await this.temples.setFeatures(temple.id, features);
    return this.existing(temple.id);
  }

  /** Replaces the temple's logo with `image`. Earlier logos stay in the file store. */
  async setLogo(templeId: string, image: Uint8Array): Promise<Temple> {
    const stored = await this.storeLogo(await this.existing(templeId), image);
    if (!stored) throw AppError.invalid({ logo: 'Not a picture. Send a PNG or a JPEG.' });
    return stored.temple;
  }

  /**
   * Assigns the temple to `email` as its admin, and makes sure that address
   * has an account. Nothing is sent: they ask for a sign-in link in the app.
   */
  async addAdmin(templeId: string, email: string): Promise<Temple> {
    const temple = await this.existing(templeId);
    await this.accounts.ensure(email);
    await this.temples.addStaff(temple.id, email, 'admin');
    return temple;
  }

  /** The temples the caller works at, with their logos. */
  async templesOf(caller: Caller): Promise<TempleListing[]> {
    const roles = await this.access.rolesOf(caller);
    return Promise.all(
      roles.map(async ({ temple, role }) => ({ temple, role, logo: await this.logoOf(temple) })),
    );
  }

  /** Keeps `image` as the temple's logo. Nothing, and nothing kept, if it is not a picture. */
  private async storeLogo(
    temple: Temple,
    image: Uint8Array,
  ): Promise<{ temple: Temple; logo: Uint8Array } | undefined> {
    const logo = await prepareLogo(image);
    if (!logo) return undefined;

    // A new key each time, so nothing goes on showing the old logo.
    const logoKey = `temples/${temple.id}/logo-${randomUUID()}.png`;
    await this.files.put(logoKey, logo, 'image/png');
    await this.temples.setLogo(temple.id, logoKey);
    return { temple: { ...temple, logoKey }, logo };
  }

  /** Refuses a name the card `template` cannot print, naming what is wrong with it. */
  private async checkName(template: string, name: string): Promise<void> {
    const problem = await this.nameProblem(template, name);
    if (problem === 'unsupported') throw AppError.invalid({ name: 'templeNameUnsupported' });
    if (problem === 'tooLong') throw AppError.invalid({ name: 'templeNameTooLong' });
  }

  /** A logo that cannot be read is left out: its temple is still listed. */
  private async logoOf(temple: Temple): Promise<Uint8Array | undefined> {
    if (!temple.logoKey) return undefined;
    try {
      return await this.files.get(temple.logoKey);
    } catch (error) {
      console.warn(`The logo of ${temple.id} could not be read.`, error);
      return undefined;
    }
  }

  private async existing(templeId: string): Promise<Temple> {
    const temple = await this.temples.find(templeId);
    if (!temple) throw AppError.notFound(`No temple has the id "${templeId}".`);
    return temple;
  }
}

/** `Drepung Loseling Canada` → `drepung-loseling-canada`. Empty if nothing is left. */
export function idFromName(name: string): string {
  return name
    .normalize('NFKD')
    .replace(/\p{M}/gu, '')
    .toLowerCase()
    .replace(/[^a-z0-9]+/g, '-')
    .replace(/^-+|-+$/g, '')
    .slice(0, 60)
    .replace(/-+$/, '');
}
