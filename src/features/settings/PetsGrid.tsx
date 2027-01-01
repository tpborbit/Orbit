/* Settings › Pets: tap a pet to let it wander, tap again to send it home. */
import { updateSettingsWith } from '../../db/repo'
import { useSettings } from '../../stores/settings'
import { BREEDS, PetSprite } from '../pets/PetArt'

export function PetsGrid() {
  const s = useSettings()
  return (
    <div className="set-block" data-testid="desk-pets">
      {(['cat', 'dog', 'other'] as const).map((g) => {
        const name = g === 'cat' ? 'Cats' : g === 'dog' ? 'Dogs' : 'Others'
        return (
          <div key={g}>
            <div className="pp-group-title">{name}</div>
            <div className="set-pets" role="group" aria-label={g === 'other' ? 'Other pets' : name}>
              {BREEDS.filter((b) => (g === 'other' ? b.species === 'goose' || b.species === 'penguin' : b.species === g)).map((p) => {
                const on = !!s.pets?.includes(p.id)
                return (
                  <button
                    key={p.id}
                    type="button"
                    className={`set-pet${on ? ' set-on' : ''}`}
                    aria-pressed={on}
                    aria-label={`${p.label} pet`}
                    onClick={() =>
                      void updateSettingsWith((cur) => {
                        const has = !!cur.pets?.includes(p.id)
                        return { pets: has ? (cur.pets ?? []).filter((x) => x !== p.id) : [...(cur.pets ?? []), p.id] }
                      })
                    }
                  >
                    <span>
                      <PetSprite kind={p.id} face={on ? 'happy' : 'open'} />
                    </span>
                    {p.label}
                  </button>
                )
              })}
            </div>
          </div>
        )
      })}
    </div>
  )
}
