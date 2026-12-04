export async function find(q) {
  for (let attempt = 0; attempt < 3; attempt++) {
    try { return await get("/search?q=" + q) } catch {}
  }
}
