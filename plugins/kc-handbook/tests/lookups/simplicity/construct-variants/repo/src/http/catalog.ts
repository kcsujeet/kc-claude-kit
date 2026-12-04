export const list = () => withRetry(() => get("/catalog"))
