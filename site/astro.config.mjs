import { defineConfig } from 'astro/config';

// GitHub project pages serve the site under /unfo. unfo.io serves it at /.
// CI sets UNFO_PAGES_BASE. Local dev leaves it unset.
const raw = process.env.UNFO_PAGES_BASE ?? '/';
const base = raw === '' || raw === '/' ? '/' : raw.replace(/\/$/, '');

export default defineConfig({
  site: base === '/' ? 'https://unfo.io' : 'https://linkstone-studios.github.io',
  base,
  output: 'static',
});
