import { z } from 'zod';

import { roles } from './temple';

// The app sends nothing when the caller works at one temple.
const templeId = z
  .string('templeRequired')
  .min(1, 'templeRequired')
  .max(60, 'templeRequired')
  .optional();

// Lower-cased, which is how a team knows the address someone signs in with.
const email = z
  .string('theirEmailRequired')
  .trim()
  .toLowerCase()
  .min(1, 'theirEmailRequired')
  .max(254, 'emailIncomplete')
  .pipe(z.email('emailIncomplete'));

// Picked from the app's own list, so a bad one is a bug in the app.
const role = z.enum(roles);

/** What `temples-team` takes. */
export const teamInput = z.object({ templeId }).nullish();

/** What `temples-invite` takes: who to put on the team, and as what. */
export const inviteInput = z.object({ templeId, email, role });

/** What `temples-setRole` takes: someone on the team, and what they now do. */
export const setRoleInput = z.object({ templeId, email, role });

/** What `temples-removeStaff` takes: who to take off the team. */
export const removeStaffInput = z.object({ templeId, email });
