/* What's new and Quick tips (the iPad has them in Settings › About & help; here also under More), with only what is so
 * on Android and the website. */
import { create } from 'zustand'
import { PaperSheet } from '../../app/paper'

type Kind = 'new' | 'tips'
const useHelp = create<{ kind: Kind | null }>(() => ({ kind: null }))
export const openHelp = (kind: Kind) => useHelp.setState({ kind })

const NEW: Array<[string, string]> = [
  ['The same app as the iPad', 'Notebooks, Today, Planner, Tasks and Projects now look and work as they do on iPhone and iPad.'],
  ['Tasks that remind you', 'Give a task a time and Samut tells you then. Settings › Reminders turns it off.'],
  ['Repeat on weekdays', 'Hold a task, Repeat, Weekdays. Or type “gym every mon thu”.'],
  ['Folders with colours', 'Hold a folder to colour, move or export it, and Select to move several things at once.'],
  ['Locked notebooks', 'Hold a notebook and Lock it: it opens with your fingerprint, face, screen lock or a password.'],
]

const TIPS: Array<[string, string]> = [
  ['Two-finger tap to undo', 'Tap the page with two fingers to undo. Three fingers to redo.'],
  ['Hold to make a shape', 'Draw a line or circle and keep the pen still at the end: it becomes a clean shape.'],
  ['Scribble to erase', 'Scribble over ink to erase it.'],
  ['S Pen button', 'Hold it to erase. In lists, press it on a notebook, folder or task for its menu.'],
  ['Hold for more', 'Hold the page to paste, type or comment; hold an item for its menu.'],
  ['Double tap', 'Zoom in, or type in a text box.'],
]

export function HelpHost() {
  const kind = useHelp((s) => s.kind)
  return (
    <PaperSheet open={!!kind} onClose={() => useHelp.setState({ kind: null })} title={kind === 'tips' ? 'Quick tips' : 'What’s new'} width={520}>
      <ul className="flex flex-col gap-4" data-testid="help-list">
        {(kind === 'tips' ? TIPS : NEW).map(([title, body]) => (
          <li key={title}>
            <div className="text-[16px] font-semibold">{title}</div>
            <div className="text-[14px] text-[var(--text-2)]">{body}</div>
          </li>
        ))}
      </ul>
    </PaperSheet>
  )
}
