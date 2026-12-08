export const pay = () => withRetry(() => post("/pay"))
