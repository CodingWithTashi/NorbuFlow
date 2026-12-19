import type { Role } from './temple';

/** Someone on a temple's team. Their email is who they are there. */
export interface TeamMember {
  email: string;
  role: Role;
  /** What they are called, once they have signed in. */
  name: string | null;
  /** Added to the team, but has never signed in. */
  pending: boolean;
}

/** What may be done to a team while its temple is locked. */
export interface TeamWrites {
  roleOf(email: string): Promise<Role | undefined>;

  find(email: string): Promise<TeamMember | undefined>;

  /** Puts `email` on the team. False, and nothing changed, if they are on it. */
  add(email: string, role: Role, invitedBy: string): Promise<boolean>;

  /** False if `email` is not on the team. */
  setRole(email: string, role: Role): Promise<boolean>;

  remove(email: string): Promise<void>;
}

export interface TeamRepository {
  /** The team, in the order its people were added. */
  list(templeId: string): Promise<TeamMember[]>;

  /**
   * Runs `work` with the temple locked, so that changes to one team happen
   * one at a time, and saves what it did together or, if it throws, not at all.
   */
  change<T>(templeId: string, work: (team: TeamWrites) => Promise<T>): Promise<T>;
}
