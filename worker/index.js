// Porta de entrada do site wareiot.com.br (o conteúdo continua sendo só a pasta site/).
// Único trabalho: www.wareiot.com.br leva para wareiot.com.br com 301, para o Google ver
// um site só, e não dois iguais. O resto vai direto para os arquivos estáticos.
export default {
  async fetch(pedido, env) {
    const url = new URL(pedido.url);
    if (url.hostname === "www.wareiot.com.br") {
      url.hostname = "wareiot.com.br";
      return Response.redirect(url.toString(), 301);
    }
    return env.ASSETS.fetch(pedido);
  },
};
