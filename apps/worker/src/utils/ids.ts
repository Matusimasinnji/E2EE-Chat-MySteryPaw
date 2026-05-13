const prefixId = (prefix: string) => `${prefix}_${crypto.randomUUID()}`;

export const newUserId = () => prefixId("user");
export const newSessionId = () => prefixId("sess");
export const newDeviceId = () => prefixId("dev");
export const newDeviceKeyId = () => prefixId("dkey");
export const newIdentityKeyId = () => prefixId("ikey");
export const newPrekeyId = () => prefixId("pkey");
export const newConversationId = () => prefixId("conv");
export const newMessageId = () => prefixId("msg");
export const newKeyEnvelopeId = () => prefixId("kenv");
export const newConversationEventId = () => prefixId("evt");
export const newAttachmentId = () => prefixId("att");
export const newRequestId = () => prefixId("req");
export const newContactCode = () => {
  const bytes = new Uint8Array(8);
  crypto.getRandomValues(bytes);
  const alphabet = "ABCDEFGHJKLMNPQRSTUVWXYZ23456789";
  return Array.from(bytes, (byte) => alphabet[byte % alphabet.length]).join("");
};
