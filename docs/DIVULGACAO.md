# Divulgação do site e do app (plano de 26/11/2026)

Objetivo: quem procura "IHM no celular", "ler CLP pelo celular" ou "app Modbus" encontra o
wareiot.com.br, chega na Play e instala. E a gente sabe, toda semana, quantos fizeram cada passo.

## Ponto de partida (medido em 26/11/2026)

| O quê | Número | Leitura |
|---|---|---|
| Visitas ao site, 14/10 a 26/11 | ~180 (amostra do Web Analytics) | quase só a home e /privacidade |
| Vindas de outro site | 0 | ninguém chegou por link, rede social ou busca |
| País | maioria EUA, depois BR, CN, AU | revisão da Play e robôs, não clientes |
| Downloads na Play | "1+" (faixa pública) | número exato só no Play Console |
| Google | o site não aparece em busca | nunca foi enviado ao Search Console |
| Versão na loja | 1.4.0 (15/10) | a 1.5.0 segue sem subir |

O site em si está pronto para busca: título e descrição por página, canonical, prévia de
compartilhamento, sitemap, robots, Lighthouse 95+ em SEO. O que falta é **ser apresentado** aos
buscadores e **ter quem aponte para ele**.

## Feito em 26/11/2026

- **HTTPS obrigatório** na zona: `http://` agora leva a `https://` com 301 (antes abria das duas
  formas, e o Google via dois sites).
- **www leva ao endereço principal**: `worker/index.js` responde 301 de `www.wareiot.com.br` para
  `wareiot.com.br`. O resto continua sendo só a pasta `site/`.
- **IndexNow**: chave em `site/eeed4e502e9c812e67c976c4be06a1b9.txt` e as 6 páginas enviadas
  (resposta 202). Bing, Yandex e outros que usam o IndexNow já foram avisados. Página nova ou mudada:
  enviar de novo (comando no fim deste arquivo).
- **Números do site num comando**: `tool/site/numeros.ps1` (visitas por semana, páginas, origem,
  país, aparelho).

## Fase 1 · Ser encontrado (esta semana)

| # | O quê | Quem | Por quê |
|---|---|---|---|
| 1 | **Google Search Console**: adicionar `wareiot.com.br` como propriedade de prefixo de URL, método **arquivo HTML**. O Pedro baixa o arquivo `google….html` e me passa; eu publico e ele clica em Verificar. Depois: enviar `sitemap.xml` e pedir indexação da home. | Pedro (login Google) + eu (publicar o arquivo) | Sem isso o Google demora meses para achar um site sem links. É também onde aparecem as palavras que trouxeram cada visita. |
| 2 | **Bing Webmaster Tools**: entrar com a mesma conta Google e importar do Search Console. | Pedro | Dois minutos. O Bing também alimenta outros buscadores. |
| 3 | **Nome na Play com a palavra que o técnico digita**: hoje é só "Ware IoT". Trocar para `Ware IoT: IHM no celular` (24 de 30, já sugerido em `docs/loja/ficha.md`). A descrição curta já fala em IHM e CLP; pode ficar. Sobe junto com a 1.5.0. | Pedro no Play Console | A Play não tem campo de palavra-chave: a busca lê o nome e as descrições. É onde está quem já quer um app. |
| 4 | **Link do site em todo lugar da Celiware**: bio do Instagram, página da loja (já existe `/products/wareiot` com link, conferido), assinatura do e-mail, perfil do Google da empresa. | Valdir | Cada link de site real ajuda o Google a confiar no domínio. |

## Fase 2 · Conteúdo que responde a buscas (semanas 2 a 4)

Técnico de automação procura pelo **problema e pela marca do CLP**, não por "Ware IoT". Uma página
por pergunta, cada uma com passo a passo e prints do próprio app:

1. "Como ver o CLP no celular por Modbus TCP" (o caso mais comum).
2. "Siemens S7-1200 no celular sem IHM" (S7 direto).
3. "Endereço 40001 do manual: qual registrador ler" (já existe no app: o tradutor de notação).
4. "Alarme da máquina no celular" (ISA-18.2, voz no fone).
5. "Inovance H3U / Delta DVP / WEG no celular" (mapas de fabricante do app).

Regra de honestidade: a página diz o que foi testado em equipamento e o que só passou em
simulador. Hoje quase tudo é simulador, então o texto fala em "compatível com o protocolo", nunca
em "testado no CLP X", até o teste real acontecer.

**YouTube**: o vídeo de apresentação de 3 min já existe
(`tool/video/saida/ware-iot-apresentacao.mp4`). Publicar no canal da Celiware com o link do site
na descrição, e cortes de 30 s (um por recurso) como Shorts. O YouTube é onde o técnico procura
"como fazer" e é a segunda maior busca.

> O site novo e as páginas de busca só sobem **junto com a 1.5.0** (ROADMAP, Agora 2), porque
> tutoriais e privacidade já descrevem a navegação nova. Isso reforça: a 1.5.0 na loja destrava a divulgação.

## Fase 3 · Distribuição (contínua, quase toda do lado da Celiware)

Cada canal leva um link com marcação própria, para o número dizer qual funciona:
`https://wareiot.com.br/?utm_source=<canal>` (ex.: `instagram`, `youtube`, `grupo-whatsapp`,
`instituto`, `caixa`).

- Instagram da Celiware: um post por recurso, com o link na bio.
- Instituto Automação: notícia sobre IHM no celular (sem ligar ao criador) e a trilha "IoT básico".
- Comunidade do Valdir (modelo Hotmart) e grupos de WhatsApp/Facebook de automação.
- QR code do site na embalagem dos produtos da loja Celiware (conversor, roteador).

## Números: o que olhar e quando

Toda segunda, 5 minutos:

```powershell
& "$HOME\Projetos\manutencao-xps\cf.ps1" usar pessoal pwsh -NoProfile -File tool/site/numeros.ps1 -Dias 7
```

| Etapa | Onde | Meta inicial (até 31/01/2027) |
|---|---|---|
| Aparecer no Google | Search Console > Desempenho: impressões | páginas indexadas e primeiras impressões |
| Visitas | `numeros.ps1` | 50 visitas reais por semana, com origem identificada |
| Clique em "baixar" → instalação | Play Console > Aquisição de usuários, `utm_source=site` | primeiros 20 instalados vindos do site |
| Instalações totais | Play Console > Estatísticas | sair da faixa "1+" para "10+" e depois "50+" |

Os números do Web Analytics são amostrados: valem como tendência. Instalação exata, só no Play
Console. A leitura automática da Play (API de relatórios) exige conta de serviço criada pelo dono
da conta: fica para quando houver volume.

## Reenviar ao IndexNow (página nova ou mudada)

A chave é o nome do arquivo `.txt` de 32 caracteres em `site/` (pública por definição: o
IndexNow confere que ela está no ar).

```bash
CHAVE=$(basename site/????????????????????????????????.txt .txt)
curl -X POST https://api.indexnow.org/indexnow -H "Content-Type: application/json" \
  -d "{\"host\":\"wareiot.com.br\",\"key\":\"$CHAVE\",\"urlList\":[\"https://wareiot.com.br/PAGINA\"]}"
```
