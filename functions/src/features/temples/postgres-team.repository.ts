import type { Database, Sql } from '../../core/database';
import type { TeamMember, TeamRepository, TeamWrites } from './team';
import type { Role } from './temple';

interface Row {
  email: string;
  role: Role;
  name: string | null;
}

// An address may have had several accounts: the name is the latest one's.
const members = `select s.email, s.role, u.display_name as name
                   from temple_staff s
                   left join lateral (
                     select display_name from users
                      where users.email = s.email
                      order by last_sign_in_at desc
                      limit 1
                   ) u on true
                  where s.temple_id = $1`;

export class PostgresTeamRepository implements TeamRepository {
  constructor(private readonly database: Database) {}

  async list(templeId: string): Promise<TeamMember[]> {
    const rows = await this.database.query<Row>(`${members} order by s.added_at, s.email`, [
      templeId,
    ]);
    return rows.map(memberOf);
  }

  async change<T>(templeId: string, work: (team: TeamWrites) => Promise<T>): Promise<T> {
    return this.database.transaction(async (tx) => {
      // The temple's lock: two admins changing each other must take turns.
      await tx.query(`select 1 from temples where id = $1 for update`, [templeId]);
      return work(writesOn(tx, templeId));
    });
  }
}

function writesOn(tx: Sql, templeId: string): TeamWrites {
  return {
    async roleOf(email) {
      const [row] = await tx.query<{ role: Role }>(
        `select role from temple_staff where temple_id = $1 and email = $2`,
        [templeId, email],
      );
      return row?.role;
    },

    async find(email) {
      const [row] = await tx.query<Row>(`${members} and s.email = $2`, [templeId, email]);
      return row && memberOf(row);
    },

    async add(email, role, invitedBy) {
      const added = await tx.query(
        `insert into temple_staff (temple_id, email, role, invited_by) values ($1, $2, $3, $4)
         on conflict (temple_id, email) do nothing
         returning email`,
        [templeId, email, role, invitedBy],
      );
      return added.length > 0;
    },

    async setRole(email, role) {
      const changed = await tx.query(
        `update temple_staff set role = $3 where temple_id = $1 and email = $2 returning email`,
        [templeId, email, role],
      );
      return changed.length > 0;
    },

    async remove(email) {
      await tx.query(`delete from temple_staff where temple_id = $1 and email = $2`, [
        templeId,
        email,
      ]);
    },
  };
}

function memberOf(row: Row): TeamMember {
  return { email: row.email, role: row.role, name: row.name, pending: row.name === null };
}
