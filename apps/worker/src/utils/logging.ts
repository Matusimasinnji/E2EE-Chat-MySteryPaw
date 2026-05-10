type SafeLogFields = {
  requestId?: string;
  code?: string;
  path?: string;
  method?: string;
  status?: number;
};

export const logError = (message: string, fields: SafeLogFields) => {
  console.error(JSON.stringify({ level: "error", message, ...fields }));
};
