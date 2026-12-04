import type { ReactNode } from 'react'
import { cx } from '../lib/util'

export function Page({ children, className, wide }: { children: ReactNode; className?: string; wide?: boolean }) {
  return (
    <div className="scroll-y h-full">
      <div className={cx('mx-auto px-4 pt-4 pb-24 sm:px-6 sm:pt-6', wide ? 'max-w-[1400px]' : 'max-w-[1100px]', className)}>{children}</div>
    </div>
  )
}

export function PageHeader({ title, subtitle, actions }: { title: ReactNode; subtitle?: ReactNode; actions?: ReactNode }) {
  return (
    <header className="mb-5 flex flex-wrap items-end justify-between gap-3 pr-0 sm:pr-40">
      <div className="min-w-0">
        <h1 className="page-title text-[28px] leading-tight font-bold tracking-tight sm:text-[34px]">{title}</h1>
        {subtitle && <div className="mt-1 text-[15px] text-[var(--text-2)]">{subtitle}</div>}
      </div>
      {actions && <div className="flex flex-wrap items-center gap-2">{actions}</div>}
    </header>
  )
}

export function Section({ title, action, children, className, id }: { title: ReactNode; action?: ReactNode; children: ReactNode; className?: string; id?: string }) {
  return (
    <section id={id} className={cx('mb-6 scroll-mt-4', className)}>
      <div className="mb-2.5 flex items-center justify-between gap-2">
        <h2 className="text-[17px] font-semibold tracking-tight">{title}</h2>
        {action}
      </div>
      {children}
    </section>
  )
}
