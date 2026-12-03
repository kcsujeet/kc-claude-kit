export function runStep(name: string, action: () => void) {
  console.log("start", name)
  action()
  console.log("done", name)
}
