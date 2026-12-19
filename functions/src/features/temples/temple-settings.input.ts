import { z } from 'zod';

import { accents } from './temple';
import { isTimeZone } from './temples.input';

// What the app sends about a temple. Each message names a `ValidationIssue`,
// unlike those of `temples.input.ts`, which a person reads in a terminal.

// A logo is a small picture; nothing larger has a reason to arrive.
const maxLogoBytes = 5 * 1024 * 1024;

// The app sends nothing when the caller works at one temple.
const templeId = z
  .string('templeRequired')
  .min(1, 'templeRequired')
  .max(60, 'templeRequired')
  .optional();

// Typed text is kept on one line: a line break or a tab becomes a space.
const oneLine = (value: string) => value.replace(/[\p{Cc}\s]+/gu, ' ').trim();

const name = z
  .string('templeNameRequired')
  .transform(oneLine)
  .pipe(z.string().min(1, 'templeNameRequired').max(80, 'templeNameTooLong'));

/** A line that may be left empty, and is when it is left out. */
const line = (longest: number) =>
  z
    .string('textTooLong')
    .transform(oneLine)
    .pipe(z.string().max(longest, 'textTooLong'))
    .default('');

/**
 * What `temples-update` takes: everything Temple settings shows, as it should
 * now be. Whether the card can print the name is the service's question.
 */
export const updateTempleInput = z.object({
  templeId,
  name,
  nameBo: line(120),
  description: line(200),
  address: line(200),
  charityRegistration: line(80),
  signatory: line(80),
  // Picked from the app's own list, so a bad one is a bug in the app.
  accent: z.enum(accents),
});

/** What `temples-uploadLogo` takes: the picture, as base64. */
export const uploadLogoInput = z.object({
  templeId,
  logo: z
    .string('photoRequired')
    .min(1, 'photoRequired')
    .max(Math.ceil(maxLogoBytes / 3) * 4, 'photoUnreadable')
    .pipe(z.base64('photoUnreadable')),
});

/** What `temples-add` takes: a temple an admin adds from the app. */
export const addTempleInput = z.object({
  // Names the temple this request adds: sent again, it returns the same one.
  id: z.uuid(),
  name,
  description: line(200),
  // The device's own, or picked from the app's list.
  timeZone: z.string().refine(isTimeZone),
});
