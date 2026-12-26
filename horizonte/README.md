# Horizonte 🏔️🏙️🏜️🌲

Demonstração de gráficos realistas para Android: um mundo aberto de **32 × 32 km (1.024 km²)**, feito com
relevo e imagens de satélite reais, para explorar **a pé, de carro, de navio, de avião e de caça**.
Cidade, deserto, florestas, fiorde, mar aberto e montanhas geladas ficam no mesmo mapa, sem telas de
carregamento entre eles.

**APK pronto:** [`dist/Horizonte.apk`](dist/Horizonte.apk) (versão 1.0.0, cerca de **103 MB**, não precisa de internet)

![cidade ao entardecer](screenshots/entardecer.jpg)

![fiorde com ponte pênsil](screenshots/ponte.jpg)

| Montanhas geladas | Avenida | Deserto |
|---|---|---|
| ![montanhas geladas](screenshots/montanhas.jpg) | ![avenida](screenshots/avenida.jpg) | ![deserto](screenshots/carro.jpg) |
| **Noite de chuva** | **Bairro antigo** | **Bosque de outono** |
| ![noite de chuva](screenshots/noite-de-chuva.jpg) | ![bairro antigo](screenshots/bairro-antigo.jpg) | ![bosque de outono](screenshots/outono.jpg) |
| **Avião** | **Caça** | **Farol** |
| ![avião](screenshots/aviao.jpg) | ![caça](screenshots/caca.jpg) | ![farol](screenshots/farol.jpg) |
| **Neblina no lago** | **Lago gelado** | **Mesas vermelhas** |
| ![neblina no lago](screenshots/neblina.jpg) | ![lago gelado](screenshots/lago-gelado.jpg) | ![mesas vermelhas](screenshots/deserto.jpg) |
| **Cabine do caça** | **Leme do navio** | **Cidade à noite** |
| ![cabine do caça](screenshots/cabine.jpg) | ![leme do navio](screenshots/leme.jpg) | ![cidade à noite](screenshots/cidade-a-noite.jpg) |

| Menu | No jogo |
|---|---|
| ![menu](screenshots/menu.jpg) | ![no jogo](screenshots/jogo.jpg) |

*As imagens são do próprio jogo, com o mesmo motor e os mesmos shaders, na qualidade "Ultra", mas foram
geradas num computador, não num celular. O jogo ainda não foi testado num aparelho de verdade: veja
[O que ainda não foi testado](#o-que-ainda-não-foi-testado).*

## Como instalar

1. Baixe [`dist/Horizonte.apk`](dist/Horizonte.apk) no celular.
2. Abra o arquivo e permita "instalar apps desconhecidos" para o navegador ou o gerenciador de arquivos.
3. Instale e jogue. A única permissão é a de vibrar.

**Requisitos:** Android 7.0 ou mais novo, processador de 64 bits (arm64) e **Vulkan 1.1**. Quanto mais forte
a GPU, melhor a imagem: a qualidade "Ultra" foi pensada para os celulares topo de linha mais recentes.
Reserve uns 200 MB de espaço e use o aparelho na horizontal.

## Como jogar

No menu, escolha por onde começar. Depois, abra o **mapa** (toque no minimapa) para marcar um destino ou ir direto
para qualquer um dos 24 lugares com nome, a pé ou já dentro de um veículo.

| Modo | Controles na tela |
|---|---|
| **A pé** | alavanca à esquerda para andar, arraste à direita para olhar; correr, pular; perto de um veículo aparece o botão de entrar. Dá para nadar. |
| **Carro** | alavanca à esquerda para virar, pedais de acelerar e frear à direita, freio de mão, buzina; "Chamar carro" no menu de pausa |
| **Navio** | manete à direita (avante e ré), alavanca à esquerda é o leme, apito |
| **Avião** | manete à direita; empurre a alavanca para cima para subir e para o lado para curvar; flapes e freio |
| **Caça** | igual ao avião; manete no máximo liga o pós-combustor; recolha o trem de pouso depois de decolar |

No alto da tela ficam os botões de **câmera** (por fora ou de dentro da cabine), **modo foto** e **pausa**. Na pausa
dá para mudar a **hora do dia**, a passagem do tempo e o **tempo**: limpo, nuvens, nublado, neblina ou tempestade.

Também funciona com teclado (WASD, Shift corre, Espaço pula ou puxa o freio de mão, E entra e sai, V troca a câmera,
R e F movem a manete, G trem de pouso, H buzina, Esc volta) e com controle (alavancas e gatilhos).

## O que há no mapa

| Região | O que ver |
|---|---|
| **Cidade** | cerca de 8.000 construções: avenidas com arranha-céus, bairro antigo, subúrbios com jardins, parque com lago, porto com guindastes, farol e aeroporto internacional; trânsito com semáforos, pedestres, vitrines com lojas mobiliadas |
| **Deserto** | mesas vermelhas, mar de dunas, cratera, cactos, uma vila e um aeródromo |
| **Florestas** | pinheiros, bosques de outono, lagos, a Vila da Mata e um campo de pouso |
| **Montanhas geladas** | o Pico Branco (2.324 m), geleiras, lago gelado, passo da neve; lá em cima a tempestade vira nevasca |
| **Mar e fiorde** | fiorde com ponte pênsil, ilhas, praias; as ondas crescem com a tempestade |

São 118 km de estradas entre as regiões, quatro pistas de pouso e veículos espalhados pelo mapa.

## Como os gráficos são feitos

- **Terreno** com relevo do USGS e cores dos satélites Sentinel-2; de perto entram pedras, penhascos, areia, neve e
  chão de mata **fotodigitalizados**, com relevo de verdade nas paredes de rocha.
- **Céu físico**: espalhamento da luz na atmosfera, nuvens volumétricas, pôr do sol, lua e estrelas. A névoa ao longe usa a mesma luz.
- **Água** com ondas simuladas, espuma, transparência conforme a profundidade e reflexos da margem, dos navios e das luzes.
- **Plantas** de árvores escaneadas, com folhas que deixam a luz passar; ao longe viram imagens que giram com a câmera.
- **Cidade**: materiais escaneados, salas com profundidade atrás das janelas, asfalto molhado que espelha faróis, poças com pingos.
- **Pessoas e veículos**: rostos, cabelo e pele com luz própria; cabines completas com painéis que funcionam, limpador e gotas no vidro.
- **Imagem**: sombras em cascata, oclusão de ambiente, raios de luz, brilho, exposição automática e nitidez adaptativa.

Nos ajustes há quatro níveis de qualidade (Baixa, Média, Alta e Ultra) e o modo **Automático**, que escolhe pelo
modelo da GPU e pela memória. A **resolução dinâmica** baixa a resolução quando o aparelho não dá conta do limite
de quadros (30, 60 ou 120).

## O que ainda não foi testado

- O APK está assinado e foi conferido (arm64, assinaturas v2 e v3), mas **nunca rodou num celular**: aqui não havia aparelho nem
  emulador. O conteúdo do APK pronto foi extraído e jogado num computador, com testes automáticos que andam, dirigem, navegam,
  voam e trocam a qualidade.
- Por isso **o desempenho em celulares é desconhecido**. Se travar ou esquentar, baixe a qualidade nos ajustes.
- Os sons são sintetizados e só foram conferidos por análise, não de ouvido.

## Como compilar

Requer o [Godot 4.8](https://godotengine.org) com os modelos de exportação para Android, Java 17 ou mais novo e
o Android SDK (`build-tools`, `platform-tools`, `cmdline-tools/latest` e `platforms/android-36`), com os dois caminhos indicados
nos ajustes do editor.

```bash
GODOT=/caminho/do/godot ./build.sh
```

O script importa os recursos, exporta e assina `dist/Horizonte.apk`. Na primeira vez ele cria uma chave de assinatura em
`keystore/`. Essa pasta não vai para o repositório: guarde uma cópia, porque o Android só instala uma atualização por
cima se ela tiver a mesma chave.

| Pasta | Conteúdo |
|---|---|
| `src/` | código do jogo (GDScript) |
| `shaders/` | terreno, céu, nuvens, água, plantas, cidade, pele, pós-processamento |
| `data/` | mapa, malhas, texturas e sons, já prontos para o celular |
| `assets/ui/` | fontes, ícones e imagens da interface |
| `tests/` | testes automáticos: jogo, física e trânsito |
| `tools/` | programas em Python, Blender e Godot que geraram o conteúdo de `data/` a partir das fontes abaixo |

Para rodar um teste no computador (precisa de Vulkan): `godot --path . -- --play=walk --q=0`. No lugar de `walk` (andar) também valem
`car` (carro), `ship` (navio), `bush` (avião), `jet` (caça), `menu`, `swim` (nadar), `crash` (bater), `drown` (afundar), `weather` (tempo),
`levels` (qualidades) e `places` (todos os lugares).

## Créditos

A lista completa, com autores e licenças, está no jogo (botão ⓘ no menu) e em [`assets/ui/credits.txt`](assets/ui/credits.txt).

- **Motor**: [Godot Engine](https://godotengine.org) (MIT)
- **Relevo**: [USGS 3D Elevation Program](https://www.usgs.gov/3d-elevation-program), domínio público
- **Cores do solo**: contém dados modificados do [Copernicus Sentinel](https://sentinels.copernicus.eu) [2019–2022]
- **Pedras, plantas, materiais e interiores**: [Poly Haven](https://polyhaven.com) (CC0)
- **Carro esportivo**: ["Car Concept"](https://github.com/KhronosGroup/glTF-Sample-Assets), © 2024 Darmstadt Graphics Group GmbH, por Eric Chadwick (CC BY 4.0), modificado
- **Bairro antigo**: ["Amazon Lumberyard Bistro"](https://developer.nvidia.com/orca/amazon-lumberyard-bistro), via [Bistro-Demo-Tweaked](https://github.com/Jamsers/Bistro-Demo-Tweaked) (CC BY 4.0), modificado
- **Palmeira**: de "Tropical Island", por [Elin](https://sketchfab.com/ElinHohler) (CC BY 4.0), modificada
- **Pessoas**: [Microsoft Rocketbox](https://github.com/microsoft/Microsoft-Rocketbox) (MIT), modificadas
- **Caça**: "experimental-fighter", dos exemplos do [PlayCanvas](https://github.com/playcanvas/engine) (MIT), modificado
- **Letras e ícones**: [Barlow](https://github.com/jpt/barlow) e outras fontes (SIL OFL 1.1), Material Icons (Apache 2.0)
- **Feitos para este projeto**: navio, avião, cabines, trânsito, prédios, casas, mapa da cidade e todos os sons
