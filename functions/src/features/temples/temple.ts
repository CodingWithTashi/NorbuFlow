/** What a person does at a temple. The names are the app's `Role` values. */
export const roles = [
  'admin',
  'geshe',
  'accountant',
  'frontDesk',
  'coordinator',
  'volunteer',
  'member',
] as const;

export type Role = (typeof roles)[number];

/** The colours a temple's app can wear. The names are the app's `AccentPreset` values. */
export const accents = [
  'maroon',
  'saffron',
  'lapisBlue',
  'jadeGreen',
  'turquoise',
  'deepGold',
] as const;

export type Accent = (typeof accents)[number];

/**
 * What a temple can switch on: a tab, or a Home card. After the dot are the
 * app's `TempleTab` and `HomeAction` values. Home and More are always shown.
 */
export const templeFeatures = [
  'tab.members',
  'tab.offerings',
  'tab.calendar',
  'home.addMember',
  'home.renew',
  'home.donate',
  'home.receipt',
  'home.checkIn',
  'home.volunteers',
  'home.announce',
  'home.assign',
  'home.letter',
  'home.hours',
  'home.reports',
  'home.tax',
  'home.team',
  'home.prayers',
  'home.pujaRequests',
  'home.calendar',
  'home.approve',
  'home.plan',
  'home.myShifts',
  'home.myCard',
] as const;

export type TempleFeature = (typeof templeFeatures)[number];

/** What a temple starts with: the parts that are ready. */
export const defaultFeatures: TempleFeature[] = ['tab.members', 'home.addMember'];

/** How long a membership runs. */
export type MembershipTerm =
  /** Every membership ends on the same day of the year. */
  | { kind: 'fixedYearEnd'; month: number; day: number }
  /** Each runs this many months from the day it is bought or renewed. */
  | { kind: 'rolling'; months: number };

/** What a temple's admin sets in the app's Temple settings. */
export interface TempleDetails {
  name: string;
  /** Its name in Tibetan. May be empty. */
  nameBo: string;
  /** A line about the temple, such as its tradition and city. May be empty. */
  description: string;
  address: string;
  charityRegistration: string;
  /** The name printed above the signature line on receipts. */
  signatory: string;
  accent: Accent;
}

/** A tenant. What differs between temples is configuration on its row, not code. */
export interface Temple extends TempleDetails {
  id: string;
  /** Where "today" is decided for the temple's dates, e.g. `America/Toronto`. */
  timeZone: string;
  /** Which card artwork and layout this temple prints. */
  cardTemplate: string;
  /** Which letterhead its support letters are set on. Null, it issues none. */
  letterTemplate: string | null;
  membershipTerm: MembershipTerm;
  /** Where its logo is in the file store, once it has one. */
  logoKey: string | null;
  /** What its app shows, by name. */
  features: TempleFeature[];
}

/** A temple being registered. */
export interface NewTemple {
  id: string;
  name: string;
  description: string;
  timeZone: string;
  cardTemplate: string;
  membershipTerm: MembershipTerm;
  features: TempleFeature[];
  /** Membership numbers: the first to hand out, and how they are written. */
  memberNumber: { next: string; prefix: string; minDigits: number };
  /**
   * Added from the app: the admin who added it, who is put on its team, and
   * the id their request carried.
   */
  addedBy?: { email: string; requestId: string };
}

/** A temple someone works at, and what they do there. */
export interface TempleRole {
  temple: Temple;
  role: Role;
}

export interface TempleRepository {
  /** The temples whose team includes `email`. */
  rolesOf(email: string): Promise<TempleRole[]>;

  find(id: string): Promise<Temple | undefined>;

  /** The temple a request from the app added, if it added one. */
  findByRequest(requestId: string): Promise<Temple | undefined>;

  /**
   * Adds a temple, with whoever added it as its admin. False, and nothing
   * added, if one already has its id or came of the same request.
   */
  create(temple: NewTemple): Promise<boolean>;

  /** Replaces what the temple's admin sets with `details`. */
  update(id: string, details: TempleDetails): Promise<void>;

  setLogo(id: string, logoKey: string): Promise<void>;

  /** Replaces what the temple's app shows with `features`. */
  setFeatures(id: string, features: TempleFeature[]): Promise<void>;

  /** Puts `email` on the temple's team as `role`, or changes their role. */
  addStaff(templeId: string, email: string, role: Role): Promise<void>;
}
