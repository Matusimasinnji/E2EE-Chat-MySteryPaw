export const buildAttachmentObjectKey = (
  userId: string,
  conversationId: string,
  attachmentId: string
) => `user/${userId}/conversation/${conversationId}/${attachmentId}.bin`;

export const createUploadPlaceholder = (objectKey: string) => ({
  uploadUrl: null,
  uploadMethod: "r2-presigned-put-todo",
  objectKey,
  expiresInSeconds: 300
});
