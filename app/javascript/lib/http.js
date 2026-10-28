import axios from 'axios'

const http = axios.create()

// O tratamento do desafio da Cloudflare (detecção, aviso e recarga) é o de
// app/assets/javascripts/cloudflare_challenge.js, que o layout carrega antes deste pacote.
function checkCloudflareChallenge(response) {
  const challenge = window.CloudflareChallenge

  if (!response || !challenge) return

  const isChallenge = challenge.isChallengeResponse({
    status: response.status,
    mitigated: response.headers['cf-mitigated'],
    contentType: response.headers['content-type'],
    body: response.data
  })

  if (isChallenge) challenge.handle()
}

http.interceptors.response.use(
  (response) => {
    checkCloudflareChallenge(response)

    return response
  },
  (error) => {
    checkCloudflareChallenge(error.response)

    return Promise.reject(error)
  }
)

export default http
