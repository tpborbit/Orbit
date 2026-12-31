/* Android, at start: the backups that are due (the iPad's shell does the same), and a word if Samut stopped last time. */
import { toast } from '../../components/glass'
import { OrbitNative, isAndroidApp } from '../../native'
import { dailyBackup, resumeBackups } from './folderBackup'

export function startAndroidSafety() {
  if (!isAndroidApp) return
  dailyBackup()
  resumeBackups()
  void OrbitNative.crashInfo({})
    .then((c) => {
      if (!c.stopped) return
      toast(c.auto ? 'Samut closed unexpectedly last time. A report was sent.' : 'Samut closed unexpectedly last time.', c.auto ? 'info' : 'error', {
        action: { label: 'Copy report', run: () => void navigator.clipboard?.writeText(c.last).then(() => toast('Report copied. Paste it in an email to samutnotesipad@gmail.com')) },
        duration: 12000,
      })
    })
    .catch(() => {})
}
