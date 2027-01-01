/* Settings › Sidebar & icons › App icons: swap any icon for one of Samut's, an emoji or your own picture. */
import { useState } from 'react'
import { NAV } from '../../app/nav'
import { PaperButton } from '../../app/paper'
import { TOOLBAR_ICON } from '../../canvas/Toolbar'
import { TOOLBAR_ITEM_LABEL } from '../../canvas/ToolbarCustomizer'
import { confirmDialog } from '../../components/glass'
import { updateSettings } from '../../db/repo'
import type { ToolbarItem } from '../../db/types'
import { useSettings } from '../../stores/settings'
import { IconPickerDialog, IconView, setCustomIcon } from '../icons/customIcons'

export function AppIcons() {
  const s = useSettings()
  const [editing, setEditing] = useState<null | { k: string; label: string }>(null)
  const groups: Array<{ title: string; items: Array<{ k: string; label: string; icon: React.ReactNode }> }> = [
    { title: 'Sidebar', items: NAV.map((n) => ({ k: `nav:${n.to}`, label: n.label, icon: n.icon(20) })) },
    { title: 'Toolbar tools', items: (Object.keys(TOOLBAR_ITEM_LABEL) as ToolbarItem[]).map((t) => ({ k: `tool:${t}`, label: TOOLBAR_ITEM_LABEL[t], icon: TOOLBAR_ICON[t] })) },
  ]
  const custom = s.customIcons ?? {}
  return (
    <div className="set-block">
      {groups.map((g) => (
        <div key={g.title}>
          <div className="pp-group-title">{g.title}</div>
          <div className="set-icons">
            {g.items.map((it) => (
              <button key={it.k} type="button" onClick={() => setEditing({ k: it.k, label: it.label })} aria-label={`Change icon for ${it.label}`} data-testid="app-icon-row">
                <span>{custom[it.k] ? <IconView choice={custom[it.k]} size={24} /> : it.icon}</span>
                <span className="set-label">{it.label}</span>
              </button>
            ))}
          </div>
        </div>
      ))}
      {Object.keys(custom).length > 0 && (
        <PaperButton
          onClick={async () => {
            if (await confirmDialog({ title: 'Reset all icons?', body: 'Every sidebar and toolbar icon goes back to the default.', confirmLabel: 'Reset' })) await updateSettings({ customIcons: {} })
          }}
        >
          Reset all
        </PaperButton>
      )}
      <IconPickerDialog
        open={!!editing}
        title={editing ? `Icon for ${editing.label}` : ''}
        current={editing ? custom[editing.k] : undefined}
        onPick={(c) => editing && void setCustomIcon(editing.k, c)}
        onClose={() => setEditing(null)}
      />
    </div>
  )
}
