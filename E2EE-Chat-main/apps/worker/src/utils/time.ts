export const nowUnixMs = () => Date.now();

export const daysFromNowMs = (days: number) => nowUnixMs() + days * 24 * 60 * 60 * 1000;
