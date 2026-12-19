import type { Caller } from '../../core/caller';
import { AppError } from '../../core/errors';
import type { Accounts } from './accounts';
import type { TeamMember, TeamRepository, TeamWrites } from './team';
import { type Role, roles } from './temple';
import type { TempleAccess } from './temple-access';

/** Whose place on a team a request is about. */
export interface TeamRequest {
  templeId?: string;
  email: string;
}

/**
 * Who is on a temple's team and what each may do. Anyone on the team may see
 * it; only its admins change it. No HTTP, no Firebase, no SQL.
 */
export class TeamService {
  constructor(
    private readonly access: TempleAccess,
    private readonly team: TeamRepository,
    private readonly accounts: Accounts,
  ) {}

  async list(caller: Caller, templeId: string | undefined): Promise<TeamMember[]> {
    const temple = await this.access.templeFor(caller, templeId, [...roles]);
    return this.team.list(temple.id);
  }

  /**
   * Puts `email` on the team, which is what lets them sign in, and makes sure
   * that address has an account. Nothing is sent: the admin tells them.
   */
  async invite(caller: Caller, request: TeamRequest & { role: Role }): Promise<TeamMember> {
    const temple = await this.access.templeFor(caller, request.templeId, ['admin']);
    await this.accounts.ensure(request.email);

    return this.team.change(temple.id, async (team) => {
      await stillAdmin(team, caller);
      if (!(await team.add(request.email, request.role, caller.email))) {
        throw AppError.conflict(
          `${request.email} is already on the team of ${temple.id}.`,
          'alreadyOnTeam',
        );
      }
      return found(await team.find(request.email), request.email);
    });
  }

  /**
   * Changes what someone does at the temple. Nobody changes their own role,
   * so the admin making a change is still one after it: a temple always has
   * somebody to run it.
   */
  async setRole(caller: Caller, request: TeamRequest & { role: Role }): Promise<TeamMember> {
    const temple = await this.access.templeFor(caller, request.templeId, ['admin']);
    notThemselves(caller, request.email);

    return this.team.change(temple.id, async (team) => {
      await stillAdmin(team, caller);
      if (!(await team.setRole(request.email, request.role))) {
        throw AppError.notFound(`${request.email} is not on the team of ${temple.id}.`);
      }
      return found(await team.find(request.email), request.email);
    });
  }

  /** Takes someone off the team. Asked again once they are gone, it does nothing. */
  async remove(caller: Caller, request: TeamRequest): Promise<void> {
    const temple = await this.access.templeFor(caller, request.templeId, ['admin']);
    notThemselves(caller, request.email);

    await this.team.change(temple.id, async (team) => {
      await stillAdmin(team, caller);
      await team.remove(request.email);
    });
  }
}

function notThemselves(caller: Caller, email: string): void {
  if (email === caller.email) {
    throw AppError.permissionDenied('Another admin must change an admin’s own place.', 'ownRole');
  }
}

/** Checked under the lock: another admin may have changed the caller meanwhile. */
async function stillAdmin(team: TeamWrites, caller: Caller): Promise<void> {
  if ((await team.roleOf(caller.email)) !== 'admin') {
    throw AppError.permissionDenied(`${caller.email} is no longer an admin of this temple.`);
  }
}

function found(member: TeamMember | undefined, email: string): TeamMember {
  if (!member) throw new Error(`${email} was saved to a team and cannot be read back.`);
  return member;
}
