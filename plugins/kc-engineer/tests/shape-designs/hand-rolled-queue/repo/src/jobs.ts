import { Queue } from "work-queue"

export const jobs = new Queue({ retries: 3 })

export function sendLater(payload: string) {
  jobs.enqueue(payload)
}
