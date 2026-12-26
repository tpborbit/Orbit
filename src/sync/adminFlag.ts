/* Is the signed-in account the admin? Asked once per account; until the answer is yes, no. */
export function adminFlag(ask: (() => Promise<boolean>) | undefined, changed: () => void) {
  let asked = ''
  let admin = ''
  return (userId: string | undefined): boolean => {
    if (!userId || !ask) return false
    if (asked !== userId) {
      asked = userId
      ask().then(
        (yes) => {
          if (!yes) return
          admin = userId
          changed()
        },
        // offline: asked again the next time
        () => {
          if (asked === userId) asked = ''
        },
      )
    }
    return admin === userId
  }
}
