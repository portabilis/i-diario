require('dotenv').config({ path: '.env.e2e' });

const { defineConfig } = require('@playwright/test');

const STORAGE_STATE = 'spec/e2e/.auth/user.json';

// O perfil é coluna de `users`, não de sessão: enquanto um destes specs está com o perfil trocado,
// todo spec que roda ao mesmo tempo na mesma conta abre com o perfil dele.
const SPECS_QUE_TROCAM_O_PERFIL = [
  '**/dispensa-de-avaliacao-sem-turma.spec.js',
  '**/frequencia-impressao-por-etapa-sem-etapa.spec.js'
];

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
      testMatch: /auth\.setup\.js/,
      // O teardown roda depois de todos os projetos que dependem do setup terminarem, com ou sem
      // falha entre eles; um projeto em `dependencies` seria pulado ao primeiro teste que falhasse.
      teardown: 'troca de perfil'
    },
    {
      name: 'chromium',
      testIgnore: ['**/auth.setup.js', ...SPECS_QUE_TROCAM_O_PERFIL],
      use: {
        browserName: 'chromium',
        storageState: STORAGE_STATE
      },
      dependencies: ['setup']
    },
    {
      name: 'troca de perfil',
      testMatch: SPECS_QUE_TROCAM_O_PERFIL,
      // Um arquivo por vez: dois specs que trocam o perfil ao mesmo tempo atropelam um ao outro.
      workers: 1,
      use: {
        browserName: 'chromium',
        storageState: STORAGE_STATE
      }
    }
  ]
});
