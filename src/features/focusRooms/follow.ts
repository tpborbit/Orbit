/* This session was started in the study, so its video follows the timer. */
let follows = false
export const studyFollows = () => follows
export const setStudyFollows = (v: boolean) => {
  follows = v
}
