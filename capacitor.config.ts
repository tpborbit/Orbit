import type { CapacitorConfig } from '@capacitor/cli'

// The iPad and Android apps: the same Orbit build (dist/) packed inside the app, so it works fully offline.
const config: CapacitorConfig = {
  appId: 'com.ponpaul.orbit',
  appName: 'Samut',
  webDir: 'dist',
  ios: {
    // the app draws behind the status bar itself (safe-area insets in CSS)
    contentInset: 'never',
    backgroundColor: '#f4f5f8',
    // no rubber-band bounce on the whole page (the canvas scrolls itself)
    scrollEnabled: false,
    limitsNavigationsToAppBoundDomains: false,
  },
  android: {
    backgroundColor: '#f4f5f8',
  },
}

export default config
