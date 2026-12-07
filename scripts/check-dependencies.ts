/**
 * @file
 *
 * Fails on an npm audit advisory or an npm warning from an install, in every npm package of the repository.
 */

import { assertCleanDependencies } from '@mnaoumov/typescript-dev-toolkit/check-dependencies';
import { wrapCliTask } from '@mnaoumov/typescript-dev-toolkit/cli-utils';

await wrapCliTask(() => assertCleanDependencies());
