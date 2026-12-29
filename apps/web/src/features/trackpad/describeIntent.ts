import type { TrackpadIntent } from './gestureRecognizer'

export function describeIntent(intent: TrackpadIntent): string {
  switch (intent.type) {
    case 'move':
      return 'Movendo o cursor'
    case 'scroll':
      return Math.abs(intent.dy) >= Math.abs(intent.dx) ? 'Rolagem vertical' : 'Rolagem horizontal'
    case 'drag':
      return intent.phase === 'end' ? 'Item solto' : 'Arrastando'
    case 'click':
      if (intent.button === 'right') return 'Clique direito'
      return intent.count === 2 ? 'Duplo clique' : 'Clique'
  }
}
