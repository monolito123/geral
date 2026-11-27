# Corre, Lula! 🏃‍♂️🥩🦆

Corredor infinito em 3D (estilo "endless runner" de 3 faixas) em que o presidente
Luiz Inácio Lula da Silva corre pela Esplanada dos Ministérios fugindo do Pato
amarelo, pegando picanhas e passando por memes no caminho.

> **Paródia não oficial, sem fins lucrativos.** Não tem ligação com nenhum político,
> partido, empresa ou com outros jogos. Personagens, cenário, sons e música são
> desenhados e sintetizados por código.

**APK pronto:** [`dist/CorreLula.apk`](dist/CorreLula.apk) (versão 2.0, cerca de **130 KB**)

| Menu | Corrida | Cama elástica | Escudo | Pôr do sol | Noite |
|---|---|---|---|---|---|
| ![menu](screenshots/menu.jpg) | ![corrida](screenshots/corrida.jpg) | ![cama elástica](screenshots/cama.jpg) | ![escudo](screenshots/escudo.jpg) | ![pôr do sol](screenshots/por-do-sol.jpg) | ![noite](screenshots/noite.jpg) |

| AeroLula | Derrota | Loja | Missões |
|---|---|---|---|
| ![aerolula](screenshots/aerolula.jpg) | ![derrota](screenshots/derrota.jpg) | ![loja](screenshots/loja.jpg) | ![missões](screenshots/missoes.jpg) |

*As imagens foram geradas pelo renderizador de testes do desktop (`desktop-test/`), que segue
as mesmas fórmulas dos shaders do jogo. No celular o desenho é feito pela GPU.*

## Como instalar

1. Baixe `dist/CorreLula.apk` no celular.
2. Abra o arquivo e permita "instalar apps desconhecidos" para o navegador ou o gerenciador de arquivos.
3. Instale e jogue. Não pede nenhuma permissão.

A versão 2.0 é assinada com a mesma chave da 1.0: instala por cima e mantém recorde e picanhas.

Requisitos: Android 4.0 ou mais novo (API 14+) com OpenGL ES 2.0.

## Como jogar

| Gesto | Ação |
|---|---|
| Deslizar ← → | trocar de faixa |
| Deslizar ↑ | pular |
| Deslizar ↓ | rolar no chão (no ar, desce rápido) |
| Voltar | pausar |

Também funciona com teclado ou controle: setas / WASD, Enter para confirmar.

- **Picanhas** são as moedas. A **picanha de ouro** vale 5.
- **Barreira baixa** ("OBRA DO PAC"): pule.
- **Faixa alta** ("FAKE NEWS", "JUROS ALTOS"...): role por baixo.
- **Ônibus parados**: desvie, ou suba pela rampa e corra em cima deles.
- **Fuscas**: pule no teto e vá de carro em carro.
- **Cama elástica**: passe por cima e o Lula é lançado lá no alto, com mortal e picanhas no ar.
- **Trem-bala** (buzina quando arranca, faróis acesos): saia da faixa!
- **Na trave**: desviar no último instante, ou deixar um trem-bala passar raspando, dá pontos extras.
- **Letras L-U-L-A** aparecem pelo caminho; juntar as quatro dá 200 picanhas e pontos em dobro.
- **Cesta básica**: caixa surpresa com 50 a 500 picanhas.
- Bater de lado faz você **tropeçar** e o Pato chega perto. Tropeçar de novo antes de
  ele se afastar e o Pato te pega.
- Na derrota dá para **continuar** pagando picanhas (50, 100, 200).

### Poderes

| Poder | Efeito |
|---|---|
| Ímã do PIX | puxa as picanhas próximas |
| AeroLula | Lula surfa no avião presidencial pegando picanhas no ar |
| Chinelo Turbo | pulo muito mais alto, com mortal |
| Faz o L! 2X | pontos em dobro (e Lula ganha a faixa presidencial) |
| Imunidade | bolha que aguenta uma batida e destrói o obstáculo |

### Missões e multiplicador

Sempre há 3 missões ativas (pular, rolar, subir em ônibus, pisar em Fuscas, passar na
trave, usar a cama elástica, juntar picanhas, correr X metros...). Cumprindo as três, o
**multiplicador de pontos** sobe (até x30) e chegam missões novas, mais difíceis.

### Loja

Cada poder pode ser melhorado 5 vezes. Visuais do Lula: Terno Presidencial, Metalúrgico do
ABC, Camisa Vermelha, Torcedor do Timão, Faixa Presidencial e Vaqueiro de Garanhuns.

### Memes no caminho

Outdoors ("FAZ O L", "O AMOR VENCEU", "ESTOCAR VENTO", "ATINGIU A META? DOBRA A META!",
"TREM-BALA: EM BREVE (DESDE 2010)", "TAXA DAS BLUSINHAS", "É VERDADE ESSE BILETE"...),
ônibus para Garanhuns, São Bernardo e Vila Euclides, barracas de "picanha do povo" soltando
fumaça, torcedores pulando com bandeiras, o Pato gigante, avisos no alto da tela que não
cobrem a pista, metas que dobram a cada distância, trombone triste na derrota e o recorde
"NUNCA ANTES NA HISTÓRIA DESTE PAÍS!".

## Gráficos

- Luz por pixel: sol, luz do céu e do chão, brilho especular em ônibus, Fuscas, trem e picanhas.
- **Ciclo de dia e noite** durante a corrida: dia, pôr do sol alaranjado, noite com estrelas e
  lua, janelas acesas, postes iluminando a pista, faróis, e o amanhecer.
- Sombras projetadas de tudo (prédios, árvores, ônibus, Lula, Pato) seguindo a posição do
  sol; com stencil quando o aparelho tem, para não escurecer em dobro.
- Monumentos de Brasília: Congresso ao fundo, Catedral, Torre de TV, Palácio do Planalto e um
  arco inspirado na Ponte JK com passarela. Ipês, buritis, pontos de ônibus e bandeiras.
- Animações: Lula com joelhos e cotovelos, rolamento, mortal no superpulo, aterrissagem que
  amassa, braços balançando ao tropeçar, gesto do "L" com a mão, estrelinhas de tontura; Pato
  que grasna abrindo o bico e pula em cima do Lula.
- Partículas (poeira, brilhos, fumaça, estilhaços do escudo, rastro do avião), confete,
  riscos de velocidade, vinheta, câmera que abre com a velocidade e inclina nas curvas.

Nada disso usa arquivos: modelos, fonte, ícones, sons e música são gerados por código.

## Compilar

Precisa de JDK 17+ e do Android SDK (build-tools e `platforms/android-35`). Não usa Gradle.

```bash
ANDROID_HOME=/caminho/do/sdk ./build.sh
# gera dist/CorreLula.apk
```

O script cria uma chave de assinatura em `keystore/` na primeira vez. Essa pasta não vai
para o repositório: um APK compilado com outra chave não instala por cima desta versão
(é preciso desinstalar a anterior antes).

Para gerar os ícones de novo: `python3 tools/make_icon.py` (usa Pillow).

## Testes no desktop

`desktop-test/` roda o mesmo código do jogo no PC, sem Android:

- `SoftGfx`: rasterizador em software com as mesmas fórmulas de luz, sombra e neblina dos shaders.
- `Harness shots <pasta> <largura> <altura>`: capturas de menu, loja, missões, corrida, cama
  elástica, AeroLula, escudo, rolamento, pôr do sol, noite, Pato, derrota e pausa.
- `Harness smart <corridas> <segundos>`: bot que testa jogadas à frente e verifica se o gerador
  de fases é justo. No último teste, sem usar poderes, as 40 corridas de 5 minutos chegaram ao fim
  (passando da velocidade máxima).
- `Harness audio <pasta>`: exporta todos os sons e a música em WAV.
- `GLRec` + `glreplay.js`: roda o `GLBackend` real sobre um `GLES20` falso que grava as chamadas,
  e reproduz no WebGL do Chromium (Playwright) para conferir erros de OpenGL e a imagem final.

```bash
# capturas
mkdir -p /tmp/dt && javac -encoding UTF-8 -d /tmp/dt \
  src/com/monolito/correlula/{Mat,Gfx,MeshBuilder,Font,Batch,World,Memes,Models,Scenery,Synth,Game}.java \
  desktop-test/{SoftGfx,AwtPainter,Harness}.java
java -Djava.awt.headless=true -cp /tmp/dt com.monolito.correlula.Harness shots /tmp 540 1170

# chamadas OpenGL reproduzidas no WebGL
mkdir -p /tmp/gl && javac -encoding UTF-8 -d /tmp/gl desktop-test/glstub/android/*/*.java \
  src/com/monolito/correlula/{Mat,Gfx,MeshBuilder,Font,Batch,World,Memes,Models,Scenery,Synth,Game,GLBackend}.java \
  desktop-test/{SoftGfx,AwtPainter,Harness,GLRec}.java
java -Djava.awt.headless=true -cp /tmp/gl com.monolito.correlula.GLRec /tmp/noite.log noite
node desktop-test/glreplay.js /tmp/noite.log /tmp/noite.png
```

## Estrutura

| Arquivo | O que faz |
|---|---|
| `World.java` | física, colisões, picanhas, poderes, itens e gerador de fases (sem Android) |
| `Game.java` | estados, câmera, dia e noite, animações, partículas, missões, HUD, menus e loja (sem Android) |
| `Scenery.java` | Esplanada gerada em blocos: pista, árvores, prédios, monumentos, outdoors, torcedores |
| `Models.java` | Lula, Pato, ônibus, trem-bala, Fusca, rampa, cama elástica, avião, Congresso |
| `MeshBuilder.java` | caixas, cilindros e esferas com normais e "luz noturna" por vértice |
| `Font.java` / `Batch.java` | atlas de texto e ícones, desenho de texto e sprites 2D/3D |
| `Synth.java` | efeitos e música sintetizados |
| `Memes.java` | todas as frases |
| `MainActivity.java`, `GLBackend.java`, `Audio.java`, `AndroidPainter.java` | a parte específica do Android |
