import { isAiReplyPending } from '../utils/messages'

export interface MessageRowProps {
  message: Message
  showBadge?: boolean
}

export const MAX_PREVIEW = 80

export function MessageRow({ message }: MessageRowProps) {
  return <li>{message.body}</li>
}
