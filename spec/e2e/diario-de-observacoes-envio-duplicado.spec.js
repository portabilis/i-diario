const { test, expect } = require('@playwright/test');

// Oráculo: o status e o corpo das duas respostas do envio duplicado do novo registro, mais o total
// da listagem filtrada pela data que o par usou.
//
// O registro é único por dia, turma, professor e componente curricular: a validação do model confere
// a combinação antes do INSERT, e o índice único do banco garante a mesma regra na gravação. Dois
// envios simultâneos passam pela validação, porque nenhum enxerga o registro do outro, e o banco
// recusa o segundo. O que separa o defeito do conserto é o que volta nesse segundo pedido: a página
// de erro (status 500, sem formulário e sem mensagem) ou o formulário renderizado com "Data já está
// em uso". Quando os dois pedidos não chegam a se sobrepor, é a validação do model que recusa o
// segundo, com o mesmo formulário e a mesma mensagem: este cenário prova o desfecho na tela, e o caso
// determinístico do índice fica no spec de controller. O total da listagem fecha o outro lado: a
// gravação acontece uma vez só.

const LISTAGEM = '/diario-de-observacoes';
const NOVO = `${LISTAGEM}/novo`;
const FORMULARIO = '#observation_diary_records_form';
const TABELA = 'table#resources';
const RESUMO = '#page_entries_info';
const CAMPO_DATA = '#observation_diary_record_date';
const ANOTACAO = '#observation-diary-record-notes textarea';
const LINK_ANOTACAO = 'Adicionar observação';
const TEXTO_ANOTACAO = 'Observação do envio duplicado no teste de ponta a ponta';
// A mensagem de `:taken` na data, como o formulário a renderiza embaixo do campo (o rótulo "Data"
// fica no label, e não dentro da mensagem).
const DATA_EM_USO = 'já está em uso';

// A tela em modo de desenvolvimento responde em segundos, e a procura pela data livre passa por
// várias listagens antes do par de envios.
test.describe.configure({ mode: 'serial', timeout: 180000 });

function paraData(texto) {
  const [dia, mes, ano] = texto.split('/');

  return new Date(Number(ano), Number(mes) - 1, Number(dia));
}

function formatarData(data) {
  const pad = (valor) => String(valor).padStart(2, '0');

  return `${pad(data.getDate())}/${pad(data.getMonth() + 1)}/${data.getFullYear()}`;
}

function diasAtras(data, dias) {
  const anterior = new Date(data);

  anterior.setDate(anterior.getDate() - dias);

  return anterior;
}

function diaUtil(data) {
  return data.getDay() !== 0 && data.getDay() !== 6;
}

function urlDaListagem(filtros) {
  const parametros = new URLSearchParams();

  Object.entries(filtros).forEach(([campo, valor]) => parametros.set(`filter[${campo}]`, valor));

  return `${LISTAGEM}?${parametros.toString()}`;
}

// O formulário abre com a data corrente do app, que é o que ancora a janela de lançamento: as datas
// candidatas saem dela para trás, e não do relógio de quem roda o teste.
async function abrirNovoRegistro(page) {
  await page.goto(NOVO);
  await expect(page.locator(FORMULARIO)).toBeVisible({ timeout: 15000 });

  const data = await page.locator(CAMPO_DATA).inputValue();

  expect(data, `data inicial fora do formato esperado em "${data}"`).toMatch(/^\d{2}\/\d{2}\/\d{4}$/);

  return paraData(data);
}

// Uma data com lançamento já não serve: o primeiro envio seria recusado pela própria validação, e o
// par nunca chegaria ao índice único. A data livre é lida da listagem, que é a mesma visão da tela
// sobre o que existe para a turma e a disciplina do perfil, e a leitura vai pela própria página para
// não pagar o download dos assets a cada data candidata.
async function dataLivre(page, referencia) {
  const candidatas = [];

  for (let dias = 1; dias <= 25; dias++) {
    const candidata = diasAtras(referencia, dias);

    if (diaUtil(candidata)) {
      candidatas.push(formatarData(candidata));
    }
  }

  return page.evaluate(async (datas) => {
    for (const data of datas) {
      const parametros = new URLSearchParams({ 'filter[by_date]': data });
      const resposta = await fetch(`/diario-de-observacoes?${parametros.toString()}`);
      const html = await resposta.text();
      const resumo = html.match(/id="page_entries_info"[\s\S]*?<\/div>/);
      const texto = (resumo ? resumo[0] : '').replace(/<[^>]*>/g, ' ').replace(/\s+/g, ' ');
      const total = texto.match(/de ([\d.,]+) no total/);

      if (!resposta.ok || total === null) {
        return { erro: `a listagem de ${data} respondeu ${resposta.status}: ${texto}` };
      }

      if (Number(total[1].replace(/\D/g, '')) === 0) {
        return { data };
      }
    }

    return { data: null };
  }, candidatas);
}

async function totalDaListagem(page, data) {
  await page.goto(urlDaListagem({ by_date: formatarData(data) }));
  await expect(page.locator(TABELA)).toBeVisible({ timeout: 15000 });

  const resumo = (await page.locator(RESUMO).innerText()).replace(/\s+/g, ' ').trim();
  const total = resumo.match(/de ([\d.,]+) no total/);

  expect(total, `total fora do formato esperado em "${resumo}"`).not.toBeNull();

  return Number(total[1].replace(/\D/g, ''));
}

// O campo de data tem máscara: escrever com o teclado é o que aplica o formato que o formulário
// aceita. O clique no campo abre o datepicker, que cobre o rodapé do formulário e devolve a data
// anterior quando o Escape o fecha com o campo preenchido: o Escape vem antes da digitação, e o Tab
// tira o foco sem reabrir o calendário.
async function preencherData(page, data) {
  const campo = page.locator(CAMPO_DATA);
  const valor = formatarData(data);

  await campo.click();
  await page.keyboard.press('Escape');
  await campo.press('ControlOrMeta+a');
  await campo.pressSequentially(valor);
  await expect(campo).toHaveValue(valor, { timeout: 5000 });
  await page.keyboard.press('Tab');
}

async function adicionarAnotacao(page) {
  await page.getByRole('link', { name: LINK_ANOTACAO }).click();
  await page.locator(ANOTACAO).first().fill(TEXTO_ANOTACAO);
}

// O corpo é o que a própria tela mandaria: o FormData do formulário, com a data digitada e a
// observação da linha que o cocoon inseriu. Os dois pedidos saem juntos, que é o que duas abas (ou o
// reenvio) fazem: o redirect do pedido aceito é seguido até a listagem, e o corpo de cada resposta
// diz qual dos dois lados voltou.
async function envioDuplicado(page) {
  const respostas = await page.evaluate(async () => {
    const formulario = document.querySelector('#observation_diary_records_form');
    const action = formulario.getAttribute('action');
    const body = new URLSearchParams(new FormData(formulario)).toString();
    const enviar = () =>
      fetch(action, {
        method: 'POST',
        headers: { 'Content-Type': 'application/x-www-form-urlencoded' },
        body,
        credentials: 'same-origin'
      }).then(async (resposta) => ({ status: resposta.status, corpo: await resposta.text() }));

    return Promise.all([enviar(), enviar()]);
  });

  return respostas.map((resposta) => ({
    status: resposta.status,
    lista: resposta.corpo.includes('id="resources-tbody"'),
    formulario: resposta.corpo.includes('id="observation_diary_records_form"'),
    corpo: resposta.corpo
  }));
}

async function cenarioDoEnvioDuplicado(page) {
  const referencia = await abrirNovoRegistro(page);
  const livre = await dataLivre(page, referencia);

  if (livre.erro) {
    throw new Error(livre.erro);
  }
  test.skip(
    livre.data === null,
    'a janela de lançamento do perfil não tem data útil sem lançamento nesta base: um dia ocupado não distingue o envio duplicado'
  );

  const data = paraData(livre.data);

  await preencherData(page, data);
  await adicionarAnotacao(page);

  return { data, respostas: await envioDuplicado(page) };
}

test.describe('Diário de observações: envio duplicado do novo registro', () => {
  test('CT-01: dois envios simultâneos, um grava e o outro volta ao formulário com "Data já está em uso"', async ({
    page
  }) => {
    const { respostas } = await cenarioDoEnvioDuplicado(page);

    const status = respostas.map((resposta) => resposta.status).sort((a, b) => a - b);

    expect(
      status,
      `o envio duplicado devolveu ${status.join(' e ')} em vez de um aceito e um recusado no formulário`
    ).toEqual([200, 200]);

    const aceitos = respostas.filter((resposta) => resposta.lista);
    const recusados = respostas.filter((resposta) => resposta.formulario);

    expect(aceitos, 'o envio duplicado não teve exatamente um pedido aceito').toHaveLength(1);
    expect(recusados, 'o envio duplicado não teve exatamente um pedido devolvido ao formulário').toHaveLength(1);
    expect(recusados[0].corpo).toContain(DATA_EM_USO);
  });

  test('CT-02: o envio recusado não grava segundo registro e devolve a observação digitada', async ({ page }) => {
    const { data, respostas } = await cenarioDoEnvioDuplicado(page);

    const recusado = respostas.find((resposta) => resposta.formulario);

    expect(await totalDaListagem(page, data), `a data ${formatarData(data)} ficou com mais de um registro`).toBe(1);
    expect(recusado.corpo).toContain(TEXTO_ANOTACAO);
  });
});
