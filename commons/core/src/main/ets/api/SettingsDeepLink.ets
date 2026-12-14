const routes: Map<string, string> = new Map<string, string>();

function register(route: string, anchors: string): void {
  for (const anchor of anchors.split(' ')) routes.set(anchor, route);
}

register('usage', 'usage usage-and-billing usage-breakdown grok-bot-usage personal-usage plan manage-plan my-plan ' +
  'usage-limits additional-usage usage-resets on-demand billing cancel-trial unified-plan');
register('models', 'model models');
register('suggestions', 'input-suggestions suggestions');
register('proactive', 'proactive-interaction proactive');
register('tasks', 'tasks task-progress');
register('migrate', 'migrate data-sharing import-memory');
register('updater', 'updates update-status rokbot-updates grok-bot-updates update-channel automatic-updates');
register('about', 'about rokbot-about');
register('avatarStyle', 'avatar-style');
register('computers', 'computer computers remote-desktop your-computer manage-devices computer-use bot-computer ' +
  'update-computer reset-computer local-execution egress');
register('connectors', 'connected-apps connectors');
register('plugins', 'plugins plugin-marketplace coding-agents workbench');
register('context', 'context context-window');
register('vault', 'auto-review auto-review-rules permissions vault');
register('push', 'notifications notification-sound-enabled notification-sound');
register('diagnostics', 'network-debugger diagnostics');
register('profile', 'account profile');
register('connection', 'general connection appearance theme accent list-arrangement language timezone voice spell-check microphone hardware-acceleration');

function routeFor(encoded: string): string {
  try { return routes.get(decodeURIComponent(encoded).trim().toLowerCase()) ?? ''; } catch { return ''; }
}

export function parseRokSettingsDeepLink(rawUrl: string): string {
  const parts = /^([a-z-]+):\/\/([^/?#]+)(\/[^?#]*)?(?:\?([^#]*))?(?:#.*)?$/i.exec(rawUrl.trim());
  if (!parts) return '';
  const scheme = parts[1].toLowerCase();
  const host = parts[2].toLowerCase();
  const path = parts[3] || '';
  if (scheme === 'rokbot-local' || scheme === 'grokbot-local') {
    return host === 'settings' ? routeFor(path.slice(1)) : '';
  }
  if ((scheme !== 'rokbot' && scheme !== 'grokbot' && scheme !== 'sand') || host !== 'app' || path !== '/v1/settings') return '';
  for (const pair of (parts[4] || '').split('&')) {
    if (pair.startsWith('id=')) return routeFor(pair.slice(3).replace(/\+/g, ' '));
  }
  return '';
}
