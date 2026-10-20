import { useEffect, useState } from 'react'

export function useMedia(query: string) {
  const [m, setM] = useState(() => window.matchMedia(query).matches)
  useEffect(() => {
    const mq = window.matchMedia(query)
    const on = () => setM(mq.matches)
    on()
    mq.addEventListener('change', on)
    return () => mq.removeEventListener('change', on)
  }, [query])
  return m
}

/** phone < 768 ≤ tablet < 1180 ≤ desktop */
export function useLayoutSize(): 'phone' | 'tablet' | 'desktop' {
  const tablet = useMedia('(min-width: 768px)')
  const desktop = useMedia('(min-width: 1180px)')
  return desktop ? 'desktop' : tablet ? 'tablet' : 'phone'
}
