// Check representation before passing a JS number to a MoonBit Int32.
export const salesforceHttpInt32 = (value: number) =>
  Number.isInteger(value) && value >= -2_147_483_648 && value <= 2_147_483_647;
