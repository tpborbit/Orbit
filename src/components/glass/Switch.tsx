export function GlassSwitch({ checked, onChange, label }: { checked: boolean; onChange: (v: boolean) => void; label: string }) {
  return (
    <button
      role="switch"
      aria-checked={checked}
      aria-label={label}
      onClick={() => onChange(!checked)}
      className="relative h-[31px] w-[51px] rounded-full transition-colors"
      style={{ background: checked ? 'var(--success)' : 'var(--pressed)' }}
    >
      <span className="absolute top-[2px] h-[27px] w-[27px] rounded-full bg-white shadow transition-transform duration-200" style={{ transform: `translateX(${checked ? 22 : 2}px)` }} />
    </button>
  )
}

