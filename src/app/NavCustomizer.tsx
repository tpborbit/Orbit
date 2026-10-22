/* Settings → Sidebar menu: put the sidebar items in your own order. */
import { ArrowDown, ArrowUp, RotateCcw } from 'lucide-react'
import { GlassButton, GlassPanel } from '../components/glass'
import { updateSettings, updateSettingsWith } from '../db/repo'
import { useSettings } from '../stores/settings'
import { orderNav } from './nav'

export function NavCustomizer() {
  const s = useSettings()
  const items = orderNav(s.navOrder)
  const move = (to: string, d: -1 | 1) =>
    void updateSettingsWith((cur) => {
      const next = orderNav(cur.navOrder).map((n) => n.to)
      const i = next.indexOf(to)
      const j = i + d
      if (i < 0 || j < 0 || j >= next.length) return {}
      ;[next[i], next[j]] = [next[j], next[i]]
      return { navOrder: next }
    })
  return (
    <GlassPanel className="p-1" data-testid="nav-customizer">
      <div className="px-3 pt-2 pb-1 text-[12px] text-[var(--text-2)]">Order of the side menu (and the phone menu). Synced with your account.</div>
      {items.map((n, i) => (
        <div key={n.to} className="flex h-11 items-center gap-3 rounded-[12px] px-3 hover:bg-[var(--hover)]" data-testid="nav-order-row">
          <span className="text-[var(--text-2)]">{n.icon(18)}</span>
          <span className="flex-1 text-[15px]">{n.label}</span>
          <GlassButton iconOnly size="sm" aria-label={`Move ${n.label} up`} icon={<ArrowUp size={15} />} disabled={i === 0} onClick={() => move(n.to, -1)} />
          <GlassButton iconOnly size="sm" aria-label={`Move ${n.label} down`} icon={<ArrowDown size={15} />} disabled={i === items.length - 1} onClick={() => move(n.to, 1)} />
        </div>
      ))}
      <div className="px-2 pt-1 pb-1">
        <GlassButton size="sm" variant="ghost" icon={<RotateCcw size={14} />} onClick={() => void updateSettings({ navOrder: undefined })}>
          Reset to default
        </GlassButton>
      </div>
    </GlassPanel>
  )
}
