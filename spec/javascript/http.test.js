/**
 * @jest-environment jsdom
 */

// A instância axios compartilhada repassa toda resposta para o tratamento central do desafio da
// Cloudflare, para que os componentes que a usam não precisem conhecer a detecção.
// O tratamento em si é do módulo do Sprockets, coberto por cloudflare_challenge.test.js.

describe('http (instância axios com o interceptor do desafio)', () => {
  let http;

  beforeEach(() => {
    jest.resetModules();
    http = require('../../app/javascript/lib/http').default;

    window.CloudflareChallenge = {
      isChallengeResponse: jest.fn(),
      handle: jest.fn()
    };
  });

  afterEach(() => {
    delete window.CloudflareChallenge;
  });

  function challengeError() {
    const error = new Error('Request failed with status code 403');

    error.response = {
      status: 403,
      headers: { 'cf-mitigated': 'challenge', 'content-type': 'text/html' },
      data: '<html></html>'
    };

    return error;
  }

  it('keeps the rejection and asks the central handler to deal with the challenge', async () => {
    window.CloudflareChallenge.isChallengeResponse.mockReturnValue(true);

    await expect(
      http.get('/x', { adapter: () => Promise.reject(challengeError()) })
    ).rejects.toThrow('Request failed with status code 403');

    expect(window.CloudflareChallenge.isChallengeResponse).toHaveBeenCalledWith({
      status: 403,
      mitigated: 'challenge',
      contentType: 'text/html',
      body: '<html></html>'
    });
    expect(window.CloudflareChallenge.handle).toHaveBeenCalledTimes(1);
  });

  it('delivers a normal response untouched', async () => {
    window.CloudflareChallenge.isChallengeResponse.mockReturnValue(false);

    const response = await http.get('/x', {
      adapter: () => Promise.resolve({
        status: 200,
        statusText: 'OK',
        headers: { 'content-type': 'application/json' },
        data: { classrooms: [] },
        config: {}
      })
    });

    expect(response.data).toEqual({ classrooms: [] });
    expect(window.CloudflareChallenge.handle).not.toHaveBeenCalled();
  });

  it('does not inspect a network error without a response', async () => {
    const error = new Error('Network Error');

    await expect(
      http.get('/x', { adapter: () => Promise.reject(error) })
    ).rejects.toThrow('Network Error');

    expect(window.CloudflareChallenge.isChallengeResponse).not.toHaveBeenCalled();
    expect(window.CloudflareChallenge.handle).not.toHaveBeenCalled();
  });

  it('propagates the rejection when the central handler is not loaded', async () => {
    delete window.CloudflareChallenge;

    await expect(
      http.get('/x', { adapter: () => Promise.reject(challengeError()) })
    ).rejects.toThrow('Request failed with status code 403');
  });
});
