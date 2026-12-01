import { Account } from './account'
export const isReady = (account: Account) => account.state === 'ready'
