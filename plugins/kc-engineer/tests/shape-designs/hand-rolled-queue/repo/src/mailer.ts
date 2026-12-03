import { jobs } from "./jobs"

export const mailLater = (to: string) => jobs.enqueue(to)
