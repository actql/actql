import {bindGcsFileListingPorts, type GcsFileListingDriver, type GcsFileListingInput}
  from '../site/gcs-file-listing.mjs';

export function runGcsFileListingFixture(options: GcsFileListingInput & Readonly<{driver: GcsFileListingDriver}>) {
  const {driver, ...input} = options;
  return driver.gcsRunFileListing(input, bindGcsFileListingPorts);
}
