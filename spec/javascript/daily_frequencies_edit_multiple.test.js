/**
 * @jest-environment jsdom
 */

// Testes de app/assets/javascripts/views/daily_frequencies/edit_multiple.js: a linha do aluno só
// trava quando o servidor decidiu que o aluno deve ser ignorado, e essa decisão chega pela <tr> em
// data-ignore-student. O badge de situação continua na tela, mas não decide mais o travamento: o
// aluno em busca ativa tem o badge e pode ter o checkbox liberado.

const fs = require('fs');
const path = require('path');

const { loadVendor } = require('./support/vendor_environment');

const SCRIPT_PATH = path.resolve(
  __dirname,
  '../../app/assets/javascripts/views/daily_frequencies/edit_multiple.js'
);

const scriptSource = fs.readFileSync(SCRIPT_PATH, 'utf-8');

function rowHtml(ignoreStudent) {
  return `
    <table>
      <tbody>
        <tr class="nested-fields" data-ignore-student="${ignoreStudent}">
          <td>
            <span class="multiline">Aluno</span>
            <span class="badge-status badge-status--active-search">Busca Ativa</span>
          </td>
          <td>
            <select data-id="type_of_teaching">
              <option value="1" selected>Tipo 1</option>
              <option value="2">Tipo 2</option>
            </select>
          </td>
          <td>
            <label class="checkbox checkbox-frequency">
              <input type="checkbox" data-id="checkbox-id">
            </label>
          </td>
        </tr>
      </tbody>
    </table>
  `;
}

const flush = () => new Promise((resolve) => setTimeout(resolve, 0));
const $ = (selector) => window.jQuery(selector);

async function loadPage(ignoreStudent) {
  document.body.innerHTML = rowHtml(ignoreStudent);
  window.eval(scriptSource);
  await flush();
}

beforeAll(async () => {
  loadVendor('jquery');
  await flush();
});

describe('daily frequency row', () => {
  afterEach(() => {
    document.body.innerHTML = '';
  });

  it('keeps the checkbox enabled for a student in active search when the row is not ignored', async () => {
    await loadPage('false');

    const checkbox = $('[data-id="checkbox-id"]');

    expect(checkbox.prop('disabled')).toBe(false);
    expect($('[data-id="type_of_teaching"]').prop('disabled')).toBe(false);
    expect($('label.checkbox-frequency').hasClass('state-disabled')).toBe(false);
  });

  it('disables the checkbox and the type of teaching when the row is ignored', async () => {
    await loadPage('true');

    const checkbox = $('[data-id="checkbox-id"]');

    expect(checkbox.prop('disabled')).toBe(true);
    expect(checkbox.prop('checked')).toBe(true);
    expect($('label.checkbox-frequency').hasClass('state-disabled')).toBe(true);
    expect($('[data-id="type_of_teaching"]').prop('disabled')).toBe(true);
    expect($('[data-id="type_of_teaching"]').val()).toBe('1');
  });
});
