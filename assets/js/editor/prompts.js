// What an empty note says before you start. Casual, never pushy; each note
// keeps the same one (picked from its id), so it doesn't change under you.
export const PROMPTS = [
  "When you're ready.",
  "What shall we work on today?",
  "Whatever's on your mind.",
  "A thought, a list, a plan…",
  "Go on, jot it down.",
]

export function promptFor(noteId) {
  const n = Math.abs(Number.parseInt(noteId, 10)) || 0
  return PROMPTS[n % PROMPTS.length]
}
