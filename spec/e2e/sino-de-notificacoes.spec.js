const { test, expect } = require('@playwright/test');

// O sino é montado no servidor pelo helper `last_system_notifications`, e o endpoint
// `system_notifications.json` devolve a mesma lista em JSON: são os dois pontos que escolhem as
// dez notificações do usuário. O oráculo é o HTML renderizado do layout, comparado ao corpo do
// endpoint, mais a idade lida do `<time>` de cada item, que tem de crescer de cima para baixo.
// Os itens existem no DOM com o dropdown fechado: quem o exibe é o `fadeIn` do jQuery, então o
// dropdown não precisa ser aberto (abrir marca as notificações como lidas) para ler a lista.

const LIMITE_DO_SINO = 10;
const ITENS_DO_SINO = '.ajax-dropdown.notifications .notification-body li';
const SEGUNDA_PAGINA = '/acompanhamento-de-infrequencias';

// Dias por unidade dos rótulos de `distance_of_time_in_words` em pt-BR. Serve só para comparar
// idades entre si: o teste não depende do texto exato, e sim da ordem que ele representa.
const DIAS_POR_UNIDADE = { minuto: 1 / 1440, hora: 1 / 24, dia: 1, mes: 30, ano: 365 };

const itensDoSino = (page) => page.locator(ITENS_DO_SINO);

const normalizar = (texto) => (texto || '').replace(/\s+/g, ' ').trim();

function idadeEmDias(rotulo) {
  const semAcento = rotulo.toLowerCase().normalize('NFD').replace(/[\u0300-\u036f]/g, '');
  const unidade = semAcento.match(/minuto|hora|dia|mes|ano/);
  expect(unidade, `rótulo de tempo não reconhecido: "${rotulo}"`).not.toBeNull();

  // Rótulos sem número ("menos de um minuto") valem uma unidade.
  const numero = semAcento.match(/\d+/);

  return (numero ? Number(numero[0]) : 1) * DIAS_POR_UNIDADE[unidade[0]];
}

async function lerSino(page) {
  return itensDoSino(page).evaluateAll((itens) =>
    itens.map((item) => ({
      titulo: item.querySelector('.from')?.textContent.trim() ?? '',
      tempo: item.querySelector('time')?.textContent.trim() ?? '',
      descricao: item.querySelector('.msg-body')?.textContent.trim() ?? '',
      link: item.querySelector('a')?.getAttribute('href') ?? ''
    }))
  );
}

async function abrirInicio(page) {
  await page.goto('/');
  await expect(page.locator('#left-panel')).toBeVisible({ timeout: 15000 });
}

test.describe('CT-01: o sino lista as dez notificações mais recentes, da mais nova para a mais antiga', () => {
  test.beforeEach(async ({ page }) => {
    await abrirInicio(page);
  });

  test('mostra dez itens, e não todos os alvos do usuário', async ({ page }) => {
    // O usuário da base de demonstração tem mais de dez alvos, então o limite é exercitado.
    await expect(itensDoSino(page)).toHaveCount(LIMITE_DO_SINO);
  });

  test('ordena por idade crescente de cima para baixo', async ({ page }) => {
    const idades = (await lerSino(page)).map((item) => idadeEmDias(item.tempo));
    const emOrdem = [...idades].sort((primeira, segunda) => primeira - segunda);

    expect(idades).toEqual(emOrdem);
  });

  test('cada item sai completo, com título, tempo, descrição e link', async ({ page }) => {
    const itens = await lerSino(page);

    expect(itens).toHaveLength(LIMITE_DO_SINO);
    for (const item of itens) {
      expect(item.titulo, `título do item "${item.descricao}"`).not.toBe('');
      expect(item.tempo, `tempo do item "${item.titulo}"`).not.toBe('');
      expect(item.descricao, `descrição do item "${item.titulo}"`).not.toBe('');
      // O roteador de destino só resolve alguns tipos de origem, e a notificação de origem sem tela no
      // app sai com destino vazio: o link não é obrigatório, mas quando existe é interno.
      expect(
        item.link === '' || item.link.startsWith('/'),
        `destino do item "${item.descricao}": "${item.link}"`
      ).toBe(true);
    }
  });
});

test.describe('CT-02: o sino e o endpoint JSON mostram a mesma lista, na mesma ordem', () => {
  test.beforeEach(async ({ page }) => {
    await abrirInicio(page);
  });

  test('o corpo do endpoint tem os mesmos dez itens do sino', async ({ page }) => {
    const sino = await lerSino(page);

    // A rota responde só JSON, e navegar até ela devolve o próprio corpo como resposta, como no
    // roteiro do seletor de contexto. A requisição pela API do Playwright (`page.request.get`)
    // não completa neste ambiente: estoura o tempo limite do teste sem resposta.
    const resposta = await page.goto('/system_notifications.json', { timeout: 30000 });

    expect(resposta.status(), 'status da resposta de /system_notifications.json').toBe(200);
    expect(resposta.headers()['content-type']).toContain('application/json');

    const corpo = await resposta.json();
    // O layout renderiza a descrição como HTML (há descrições com `<b>`), e o JSON a devolve crua:
    // a comparação usa o texto que o navegador extrai dela, como o `textContent` lido do sino.
    const descricoesEmTexto = await page.evaluate(
      (descricoes) =>
        descricoes.map((html) => new DOMParser().parseFromString(html ?? '', 'text/html').body.textContent),
      corpo.system_notifications.map((notificacao) => notificacao.description)
    );
    const doEndpoint = corpo.system_notifications.map((notificacao, indice) => ({
      titulo: normalizar(notificacao.title),
      tempo: normalizar(notificacao.distance_in_words),
      descricao: normalizar(descricoesEmTexto[indice]),
      link: notificacao.link
    }));

    expect(doEndpoint).toHaveLength(LIMITE_DO_SINO);
    expect(doEndpoint).toEqual(
      sino.map((item) => ({
        titulo: normalizar(item.titulo),
        tempo: normalizar(item.tempo),
        descricao: normalizar(item.descricao),
        link: item.link
      }))
    );
  });
});

test.describe('CT-03: o sino é o mesmo em qualquer página, porque o layout o monta em todas', () => {
  test('a segunda página traz os mesmos dez itens, na mesma ordem', async ({ page }) => {
    await abrirInicio(page);
    const naInicio = await lerSino(page);

    await page.goto(SEGUNDA_PAGINA);
    await expect(page.locator('#left-panel')).toBeVisible({ timeout: 15000 });
    const naSegundaPagina = await lerSino(page);

    expect(naSegundaPagina).toEqual(naInicio);
  });
});
