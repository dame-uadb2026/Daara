// Génère config.js à partir des variables d'environnement de l'hébergeur (aucune clé dans le code).
// Variables : SUPABASE_URL et SUPABASE_ANON_KEY (clé PUBLIQUE uniquement).
//  - Aucune des deux : le site est publié VERROUILLÉ (« Configuration manquante ») — pratique pour tester l'hébergement.
//  - Une seule des deux, ou une clé secrète / service_role : le déploiement échoue volontairement.
const fs = require('fs');
const url = process.env.SUPABASE_URL, key = process.env.SUPABASE_ANON_KEY;
if (!url && !key) {
  console.warn('⚠️  SUPABASE_URL et SUPABASE_ANON_KEY absentes : aucun config.js généré. Le site sera publié verrouillé (« Configuration manquante »).');
  process.exit(0);
}
if (!url || !key) { console.error('SUPABASE_URL et SUPABASE_ANON_KEY doivent être renseignées toutes les deux.'); process.exit(1); }
function unsafe(k) {
  if (/^sb_secret_/.test(k)) return true;
  const p = k.split('.');
  if (p.length === 3) { try { return JSON.parse(Buffer.from(p[1], 'base64url').toString()).role === 'service_role'; } catch (e) { return true; } }
  return false;
}
if (unsafe(key)) { console.error('Clé refusée : n\'utilisez jamais la clé secrète / service_role.'); process.exit(1); }
fs.writeFileSync('config.js', 'window.DAARA_CONFIG=' + JSON.stringify({ SUPABASE_URL: url.replace(/\/+$/, ''), SUPABASE_ANON_KEY: key }) + ';\n');
console.log('config.js généré pour', url);
