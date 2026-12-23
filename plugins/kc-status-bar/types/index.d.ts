// The engine's own SessionRateLimit, written out: a contract may import nothing.
export type Limit = { kind: string; percentUsed: number; resetsAt?: string }

declare module 'claude-code' {
  interface PluginState {
    'kc-status-bar': { limits: readonly Limit[]; now: number; model: string | null; branch: string | null }
  }
}
