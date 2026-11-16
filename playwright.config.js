require('dotenv').config({ path: '.env.e2e' });

const { defineConfig } = require('@playwright/test');

const STORAGE_STATE = 'spec/e2e/.auth/user.json';

module.exports = defineConfig({
  testDir: './spec/e2e',
  // Duas navegações na listagem mais pesada passam de 30 s quando o app em modo de
  // desenvolvimento disputa o núcleo com os outros navegadores.
  timeout: 60000,
  // O default do Playwright é metade dos núcleos que o sistema operacional reporta:
  // numa máquina que reporta muitos núcleos e atende com poucos, quatro navegadores
  // saturam as 5 threads do Puma e toda listagem passa dos 30 s.
  workers: 2,
  retries: 1,
  use: {
    baseURL: process.env.E2E_BASE_URL || 'http://entity.localhost:3000',
    headless: true,
    locale: 'pt-BR',
    screenshot: 'only-on-failure',
    trace: 'on-first-retry'
  },
  projects: [
    {
      name: 'setup',
      testMatch: /auth\.setup\.js/
    },
    {
      name: 'chromium',
      testIgnore: ['**/auth.setup.js'],
      use: {
        browserName: 'chromium',
        storageState: STORAGE_STATE
      },
      dependencies: ['setup']
    }
  ]
});
