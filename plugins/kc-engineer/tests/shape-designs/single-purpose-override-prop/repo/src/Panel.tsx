type PanelProps = { title: string; renderFooter?: () => JSX.Element; children: JSX.Element }

export function Panel({ title, renderFooter, children }: PanelProps) {
  return <section><h2>{title}</h2>{children}{renderFooter?.()}</section>
}
