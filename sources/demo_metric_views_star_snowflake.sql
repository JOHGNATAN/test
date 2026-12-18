-- =====================================================================
-- DEMO METRIC VIEWS: STAR SCHEMA x SNOWFLAKE SCHEMA
-- =====================================================================
-- O que este script faz:
--   1. Cria dois schemas: demo_mv_snowflake (normalizado) e demo_mv_star (desnormalizado)
--   2. Gera dados fictícios de vendas (2023 a 2025, ~200 mil vendas)
--   3. Os DOIS modelos recebem exatamente os mesmos dados, então as
--      metric views dos dois devem dar o mesmo número (bom para testar)
--   4. Cria metric views de exemplo e consultas de validação
--
-- ANTES DE RODAR:
--   - Troque "sandbox" pelo nome do seu catálogo (Localizar e substituir
--     em todo o arquivo, porque o YAML das metric views usa nomes completos)
--   - Precisa de: USE CATALOG, CREATE SCHEMA no catálogo
--   - Rode em um SQL warehouse ou cluster com DBR 17.3+ (para window measures)
--
-- Tempo estimado: 1 a 3 minutos em um SQL warehouse pequeno.
-- =====================================================================


-- ---------------------------------------------------------------------
-- PASSO 0. Preparar o ambiente
-- ---------------------------------------------------------------------

-- USE CATALOG: define o catálogo padrão da sessão.
USE CATALOG sandbox;

-- DROP SCHEMA ... CASCADE: apaga o schema e TUDO dentro dele (tabelas, views).
--   IF EXISTS evita erro se ainda não existir. Serve para rodar o script de novo
--   do zero. ATENÇÃO: só use com estes nomes de demo.
DROP SCHEMA IF EXISTS sandbox.demo_mv_star CASCADE;
DROP SCHEMA IF EXISTS sandbox.demo_mv_snowflake CASCADE;

-- CREATE SCHEMA: cria o "banco" lógico onde as tabelas vão ficar.
--   COMMENT documenta o objeto no Catalog Explorer.
CREATE SCHEMA sandbox.demo_mv_snowflake COMMENT 'Demo metric views: modelo floco de neve (dimensões normalizadas)';
CREATE SCHEMA sandbox.demo_mv_star      COMMENT 'Demo metric views: modelo estrela (dimensões desnormalizadas)';


-- =====================================================================
-- PARTE 1. SNOWFLAKE SCHEMA (floco de neve)
-- =====================================================================
-- Hierarquias quebradas em várias tabelas:
--   cliente -> cidade -> estado -> região
--   produto -> subcategoria -> categoria
--   loja    -> cidade
--
-- Padrão usado em cada tabela:
--   CREATE TABLE (colunas tipadas) + PRIMARY KEY/FOREIGN KEY
--   e depois INSERT INTO ... para carregar os dados.
--
-- Sobre as constraints no Databricks:
--   PRIMARY KEY e FOREIGN KEY são INFORMATIVAS: o Databricks NÃO bloqueia
--   dados duplicados ou órfãos. Elas documentam o modelo, aparecem no
--   Catalog Explorer e ajudam o otimizador.
--   RELY diz ao otimizador "pode confiar que a chave é única", o que
--   permite otimizações (ex.: eliminar joins desnecessários).
--   Coluna de PRIMARY KEY precisa ser NOT NULL.
-- ---------------------------------------------------------------------

-- 1.1 Região ----------------------------------------------------------
CREATE TABLE sandbox.demo_mv_snowflake.dim_regiao (
  sk_regiao   INT    NOT NULL COMMENT 'Chave da região',
  nome_regiao STRING          COMMENT 'Nome da região do Brasil',
  CONSTRAINT pk_regiao PRIMARY KEY (sk_regiao) RELY
) COMMENT 'Regiões do Brasil';

-- INSERT INTO ... VALUES: insere linhas escritas à mão, uma por parênteses.
INSERT INTO sandbox.demo_mv_snowflake.dim_regiao VALUES
  (1, 'Sudeste'), (2, 'Sul'), (3, 'Nordeste'), (4, 'Centro-Oeste'), (5, 'Norte');

-- 1.2 Estado ----------------------------------------------------------
-- FOREIGN KEY (coluna) REFERENCES tabela(coluna): diz que sk_regiao aponta
-- para a chave da dim_regiao. É isso que forma o "floco".
CREATE TABLE sandbox.demo_mv_snowflake.dim_estado (
  sk_estado   INT    NOT NULL,
  uf          STRING COMMENT 'Sigla do estado',
  nome_estado STRING,
  sk_regiao   INT,
  CONSTRAINT pk_estado PRIMARY KEY (sk_estado) RELY,
  CONSTRAINT fk_estado_regiao FOREIGN KEY (sk_regiao) REFERENCES sandbox.demo_mv_snowflake.dim_regiao (sk_regiao)
) COMMENT 'Estados, ligados à região';

INSERT INTO sandbox.demo_mv_snowflake.dim_estado VALUES
  (1,  'SP', 'São Paulo',          1),
  (2,  'RJ', 'Rio de Janeiro',     1),
  (3,  'MG', 'Minas Gerais',       1),
  (4,  'PR', 'Paraná',             2),
  (5,  'RS', 'Rio Grande do Sul',  2),
  (6,  'SC', 'Santa Catarina',     2),
  (7,  'BA', 'Bahia',              3),
  (8,  'PE', 'Pernambuco',         3),
  (9,  'CE', 'Ceará',              3),
  (10, 'GO', 'Goiás',              4),
  (11, 'DF', 'Distrito Federal',   4),
  (12, 'AM', 'Amazonas',           5),
  (13, 'PA', 'Pará',               5);

-- 1.3 Cidade ----------------------------------------------------------
CREATE TABLE sandbox.demo_mv_snowflake.dim_cidade (
  sk_cidade   INT NOT NULL,
  nome_cidade STRING,
  sk_estado   INT,
  CONSTRAINT pk_cidade PRIMARY KEY (sk_cidade) RELY,
  CONSTRAINT fk_cidade_estado FOREIGN KEY (sk_estado) REFERENCES sandbox.demo_mv_snowflake.dim_estado (sk_estado)
) COMMENT 'Cidades, ligadas ao estado';

INSERT INTO sandbox.demo_mv_snowflake.dim_cidade VALUES
  (1,  'São Paulo',      1),
  (2,  'Campinas',       1),
  (3,  'Rio de Janeiro', 2),
  (4,  'Niterói',        2),
  (5,  'Belo Horizonte', 3),
  (6,  'Curitiba',       4),
  (7,  'Porto Alegre',   5),
  (8,  'Florianópolis',  6),
  (9,  'Salvador',       7),
  (10, 'Recife',         8),
  (11, 'Fortaleza',      9),
  (12, 'Goiânia',        10),
  (13, 'Brasília',       11),
  (14, 'Manaus',         12),
  (15, 'Belém',          13);

-- 1.4 Cliente ---------------------------------------------------------
CREATE TABLE sandbox.demo_mv_snowflake.dim_cliente (
  sk_cliente    INT NOT NULL,
  nome_cliente  STRING,
  segmento      STRING COMMENT 'Varejo, Pequenas Empresas ou Corporativo',
  data_cadastro DATE,
  sk_cidade     INT,
  CONSTRAINT pk_cliente PRIMARY KEY (sk_cliente) RELY,
  CONSTRAINT fk_cliente_cidade FOREIGN KEY (sk_cidade) REFERENCES sandbox.demo_mv_snowflake.dim_cidade (sk_cidade)
) COMMENT 'Clientes, ligados à cidade';

-- Aqui os dados são GERADOS em vez de digitados:
--   range(2000)       -> função de tabela que gera 2000 linhas com a coluna id (0 a 1999)
--   hash(id, 'texto') -> número "aleatório" mas sempre igual para o mesmo id
--                        (resultado reproduzível: toda vez que rodar, mesmos dados)
--   pmod(x, n)        -> resto da divisão sempre positivo (0 a n-1)
--   lpad(txt, 5, '0') -> completa com zeros à esquerda: 7 -> 00007
--   date_add(data, n) -> soma n dias a uma data
-- Distribuição de segmento: 70% Varejo, 20% Pequenas Empresas, 10% Corporativo.
INSERT INTO sandbox.demo_mv_snowflake.dim_cliente
SELECT
  CAST(id + 1 AS INT)                                              AS sk_cliente,
  concat('Cliente ', lpad(CAST(id + 1 AS STRING), 5, '0'))         AS nome_cliente,
  CASE
    WHEN pmod(hash(id, 'segmento'), 100) < 70 THEN 'Varejo'
    WHEN pmod(hash(id, 'segmento'), 100) < 90 THEN 'Pequenas Empresas'
    ELSE 'Corporativo'
  END                                                              AS segmento,
  date_add(DATE'2021-01-01', pmod(hash(id, 'cadastro'), 1460))     AS data_cadastro,
  pmod(hash(id, 'cidade'), 15) + 1                                 AS sk_cidade
FROM range(2000);

-- 1.5 Categoria -------------------------------------------------------
CREATE TABLE sandbox.demo_mv_snowflake.dim_categoria (
  sk_categoria   INT NOT NULL,
  nome_categoria STRING,
  CONSTRAINT pk_categoria PRIMARY KEY (sk_categoria) RELY
) COMMENT 'Categorias de produto';

INSERT INTO sandbox.demo_mv_snowflake.dim_categoria VALUES
  (1, 'Eletrônicos'), (2, 'Casa'), (3, 'Moda'), (4, 'Esporte');

-- 1.6 Subcategoria ----------------------------------------------------
CREATE TABLE sandbox.demo_mv_snowflake.dim_subcategoria (
  sk_subcategoria   INT NOT NULL,
  nome_subcategoria STRING,
  sk_categoria      INT,
  CONSTRAINT pk_subcategoria PRIMARY KEY (sk_subcategoria) RELY,
  CONSTRAINT fk_subcategoria_categoria FOREIGN KEY (sk_categoria) REFERENCES sandbox.demo_mv_snowflake.dim_categoria (sk_categoria)
) COMMENT 'Subcategorias, ligadas à categoria';

INSERT INTO sandbox.demo_mv_snowflake.dim_subcategoria VALUES
  (1, 'Smartphones', 1),
  (2, 'Notebooks',   1),
  (3, 'Acessórios',  1),
  (4, 'Móveis',      2),
  (5, 'Cozinha',     2),
  (6, 'Calçados',    3),
  (7, 'Roupas',      3),
  (8, 'Fitness',     4),
  (9, 'Ciclismo',    4);

-- 1.7 Produto ---------------------------------------------------------
CREATE TABLE sandbox.demo_mv_snowflake.dim_produto (
  sk_produto      INT NOT NULL,
  nome_produto    STRING,
  sk_subcategoria INT,
  preco_lista     DECIMAL(10,2),
  custo_unitario  DECIMAL(10,2),
  CONSTRAINT pk_produto PRIMARY KEY (sk_produto) RELY,
  CONSTRAINT fk_produto_subcategoria FOREIGN KEY (sk_subcategoria) REFERENCES sandbox.demo_mv_snowflake.dim_subcategoria (sk_subcategoria)
) COMMENT 'Produtos, ligados à subcategoria';

-- 3 modelos (A, B, C) por subcategoria = 27 produtos.
--   WITH precos AS (...)  -> CTE: uma "tabela temporária" só desta consulta,
--                            com o preço base de cada subcategoria
--   CROSS JOIN range(3)   -> multiplica cada subcategoria por 3 linhas (n = 0, 1, 2)
--   ROW_NUMBER() OVER (ORDER BY ...) -> numera as linhas 1, 2, 3... para virar a chave
--   char(65 + n)          -> letra ASCII: 65 = A, 66 = B, 67 = C
--   custo = 60% do preço  -> margem bruta de 40% antes do desconto
INSERT INTO sandbox.demo_mv_snowflake.dim_produto
WITH precos AS (
  SELECT * FROM VALUES
    (1, 1800.00), (2, 4200.00), (3, 120.00), (4, 1500.00), (5, 250.00),
    (6, 300.00),  (7, 90.00),   (8, 400.00), (9, 2500.00)
  AS t(sk_subcategoria, preco_base)
)
SELECT
  CAST(ROW_NUMBER() OVER (ORDER BY s.sk_subcategoria, n.id) AS INT)       AS sk_produto,
  concat(s.nome_subcategoria, ' Modelo ', char(65 + n.id))                AS nome_produto,
  s.sk_subcategoria,
  CAST(p.preco_base * (1 + n.id * 0.35)       AS DECIMAL(10,2))           AS preco_lista,
  CAST(p.preco_base * (1 + n.id * 0.35) * 0.6 AS DECIMAL(10,2))           AS custo_unitario
FROM sandbox.demo_mv_snowflake.dim_subcategoria s
JOIN precos p ON p.sk_subcategoria = s.sk_subcategoria
CROSS JOIN range(3) n;

-- 1.8 Loja ------------------------------------------------------------
CREATE TABLE sandbox.demo_mv_snowflake.dim_loja (
  sk_loja   INT NOT NULL,
  nome_loja STRING,
  canal     STRING COMMENT 'Física ou Online',
  sk_cidade INT,
  CONSTRAINT pk_loja PRIMARY KEY (sk_loja) RELY,
  CONSTRAINT fk_loja_cidade FOREIGN KEY (sk_cidade) REFERENCES sandbox.demo_mv_snowflake.dim_cidade (sk_cidade)
) COMMENT 'Lojas físicas e canais online';

INSERT INTO sandbox.demo_mv_snowflake.dim_loja VALUES
  (1,  'Loja Paulista',   'Física', 1),
  (2,  'Loja Campinas',   'Física', 2),
  (3,  'Loja Copacabana', 'Física', 3),
  (4,  'Loja Savassi',    'Física', 5),
  (5,  'Loja Batel',      'Física', 6),
  (6,  'Loja Moinhos',    'Física', 7),
  (7,  'Loja Barra',      'Física', 9),
  (8,  'Loja Boa Viagem', 'Física', 10),
  (9,  'E-commerce',      'Online', 1),
  (10, 'App',             'Online', 1);

-- 1.9 Data (calendário) -----------------------------------------------
CREATE TABLE sandbox.demo_mv_snowflake.dim_data (
  sk_data         INT NOT NULL COMMENT 'Chave no formato AAAAMMDD',
  data            DATE,
  ano             INT,
  trimestre       INT,
  mes             INT,
  nome_mes        STRING,
  inicio_mes      DATE COMMENT 'Primeiro dia do mês, bom para agrupar por mês',
  dia_semana      INT  COMMENT '1 = domingo ... 7 = sábado',
  nome_dia_semana STRING,
  fim_de_semana   BOOLEAN,
  CONSTRAINT pk_data PRIMARY KEY (sk_data) RELY
) COMMENT 'Calendário diário de 2023 a 2025';

--   sequence(inicio, fim, INTERVAL 1 DAY) -> gera um array com todos os dias
--   explode(array)        -> transforma cada item do array em uma linha
--   date_format(d, 'yyyyMMdd') -> data como texto 20240131, depois CAST para INT
--   element_at(array, n)  -> pega o n-ésimo item (começa em 1); usado para nomes em português
--   date_trunc('MONTH', d)-> volta a data para o dia 1 do mês
INSERT INTO sandbox.demo_mv_snowflake.dim_data
SELECT
  CAST(date_format(d, 'yyyyMMdd') AS INT)                                AS sk_data,
  d                                                                      AS data,
  year(d)                                                                AS ano,
  quarter(d)                                                             AS trimestre,
  month(d)                                                               AS mes,
  element_at(array('Janeiro','Fevereiro','Março','Abril','Maio','Junho','Julho',
                   'Agosto','Setembro','Outubro','Novembro','Dezembro'), month(d)) AS nome_mes,
  CAST(date_trunc('MONTH', d) AS DATE)                                   AS inicio_mes,
  dayofweek(d)                                                           AS dia_semana,
  element_at(array('Domingo','Segunda','Terça','Quarta','Quinta','Sexta','Sábado'), dayofweek(d)) AS nome_dia_semana,
  dayofweek(d) IN (1, 7)                                                 AS fim_de_semana
FROM (SELECT explode(sequence(DATE'2023-01-01', DATE'2025-12-31', INTERVAL 1 DAY)) AS d);

-- 1.10 Fato de vendas -------------------------------------------------
CREATE TABLE sandbox.demo_mv_snowflake.fato_vendas (
  id_venda       BIGINT NOT NULL,
  sk_data        INT,
  sk_cliente     INT,
  sk_produto     INT,
  sk_loja        INT,
  quantidade     INT,
  preco_unitario DECIMAL(10,2),
  desconto       DECIMAL(4,2) COMMENT 'Percentual de desconto: 0.10 = 10%',
  valor_bruto    DECIMAL(14,2) COMMENT 'quantidade x preço, sem desconto',
  valor_liquido  DECIMAL(14,2) COMMENT 'valor bruto com desconto aplicado',
  custo_total    DECIMAL(14,2),
  status         STRING COMMENT 'CONCLUIDO, CANCELADO ou DEVOLVIDO',
  CONSTRAINT pk_fato_vendas PRIMARY KEY (id_venda) RELY,
  CONSTRAINT fk_vendas_data    FOREIGN KEY (sk_data)    REFERENCES sandbox.demo_mv_snowflake.dim_data (sk_data),
  CONSTRAINT fk_vendas_cliente FOREIGN KEY (sk_cliente) REFERENCES sandbox.demo_mv_snowflake.dim_cliente (sk_cliente),
  CONSTRAINT fk_vendas_produto FOREIGN KEY (sk_produto) REFERENCES sandbox.demo_mv_snowflake.dim_produto (sk_produto),
  CONSTRAINT fk_vendas_loja    FOREIGN KEY (sk_loja)    REFERENCES sandbox.demo_mv_snowflake.dim_loja (sk_loja)
) COMMENT 'Uma linha por venda (item). Grão: venda';

-- 200 mil vendas. Detalhes pensados para as demos:
--   * Datas: SQRT puxa mais vendas para os anos recentes, então há
--     crescimento ano a ano (bom para a demo de YoY com window measures)
--   * Quantidade depende do segmento: Corporativo compra muito mais.
--     Como Corporativo é só 10% dos clientes, a "média das médias" por
--     segmento fica bem diferente do ticket médio real (demo do slide 9)
--   * Status: 90% concluído, 6% cancelado, 4% devolvido
--     (bom para medidas com FILTER e taxa de cancelamento)
INSERT INTO sandbox.demo_mv_snowflake.fato_vendas
WITH base AS (
  SELECT
    id + 1                                                                         AS id_venda,
    date_add(DATE'2023-01-01',
             CAST(FLOOR(1096 * SQRT(pmod(hash(id, 'data'), 1000000) / 1000000.0)) AS INT)) AS data_venda,
    pmod(hash(id, 'cliente'), 2000) + 1                                            AS sk_cliente,
    pmod(hash(id, 'produto'), 27) + 1                                              AS sk_produto,
    pmod(hash(id, 'loja'), 10) + 1                                                 AS sk_loja,
    pmod(hash(id, 'qtd'), 1000)                                                    AS sorteio_qtd,
    element_at(array(0.00, 0.00, 0.00, 0.05, 0.10, 0.15), pmod(hash(id, 'desconto'), 6) + 1) AS desconto,
    pmod(hash(id, 'status'), 100)                                                  AS sorteio_status
  FROM range(200000)
),
-- Segunda CTE: calcula a quantidade usando o segmento do cliente
com_qtd AS (
  SELECT
    b.*,
    CAST(CASE c.segmento
           WHEN 'Corporativo'       THEN pmod(b.sorteio_qtd, 16) + 5   -- 5 a 20 unidades
           WHEN 'Pequenas Empresas' THEN pmod(b.sorteio_qtd, 6)  + 2   -- 2 a 7
           ELSE                          pmod(b.sorteio_qtd, 3)  + 1   -- 1 a 3
         END AS INT) AS quantidade
  FROM base b
  JOIN sandbox.demo_mv_snowflake.dim_cliente c ON c.sk_cliente = b.sk_cliente
)
SELECT
  b.id_venda,
  CAST(date_format(b.data_venda, 'yyyyMMdd') AS INT)                AS sk_data,
  b.sk_cliente,
  b.sk_produto,
  b.sk_loja,
  b.quantidade,
  p.preco_lista                                                     AS preco_unitario,
  b.desconto,
  CAST(b.quantidade * p.preco_lista                    AS DECIMAL(14,2)) AS valor_bruto,
  CAST(b.quantidade * p.preco_lista * (1 - b.desconto) AS DECIMAL(14,2)) AS valor_liquido,
  CAST(b.quantidade * p.custo_unitario                 AS DECIMAL(14,2)) AS custo_total,
  CASE
    WHEN b.sorteio_status < 90 THEN 'CONCLUIDO'
    WHEN b.sorteio_status < 96 THEN 'CANCELADO'
    ELSE 'DEVOLVIDO'
  END                                                               AS status
FROM com_qtd b
JOIN sandbox.demo_mv_snowflake.dim_produto p ON p.sk_produto = b.sk_produto;


-- =====================================================================
-- PARTE 2. STAR SCHEMA (estrela)
-- =====================================================================
-- Mesmos dados, mas cada dimensão é UMA tabela "larga":
--   dim_cliente já traz cidade, UF, estado e região
--   dim_produto já traz subcategoria e categoria
--   dim_loja    já traz cidade, UF e região
-- A fato e o calendário são iguais aos do floco de neve.
-- As dimensões são montadas com JOIN das tabelas normalizadas da Parte 1.
-- ---------------------------------------------------------------------

-- 2.1 Data ------------------------------------------------------------
-- CREATE TABLE ... LIKE: copia só a ESTRUTURA (colunas e tipos) de outra tabela.
--   Depois o INSERT INTO ... SELECT * copia os dados.
--   Constraints não vêm junto no LIKE, então são adicionadas com ALTER TABLE.
CREATE TABLE sandbox.demo_mv_star.dim_data LIKE sandbox.demo_mv_snowflake.dim_data;
INSERT INTO sandbox.demo_mv_star.dim_data SELECT * FROM sandbox.demo_mv_snowflake.dim_data;
ALTER TABLE sandbox.demo_mv_star.dim_data ALTER COLUMN sk_data SET NOT NULL;
ALTER TABLE sandbox.demo_mv_star.dim_data ADD CONSTRAINT pk_data PRIMARY KEY (sk_data) RELY;
COMMENT ON TABLE sandbox.demo_mv_star.dim_data IS 'Calendário diário de 2023 a 2025';

-- 2.2 Cliente (desnormalizado) ----------------------------------------
CREATE TABLE sandbox.demo_mv_star.dim_cliente (
  sk_cliente    INT NOT NULL,
  nome_cliente  STRING,
  segmento      STRING,
  data_cadastro DATE,
  cidade        STRING,
  uf            STRING,
  estado        STRING,
  regiao        STRING,
  CONSTRAINT pk_cliente PRIMARY KEY (sk_cliente) RELY
) COMMENT 'Clientes com a geografia já embutida (estrela)';

-- JOIN em cadeia: cliente -> cidade -> estado -> região, achatando tudo em uma linha.
INSERT INTO sandbox.demo_mv_star.dim_cliente
SELECT
  c.sk_cliente, c.nome_cliente, c.segmento, c.data_cadastro,
  ci.nome_cidade, e.uf, e.nome_estado, r.nome_regiao
FROM sandbox.demo_mv_snowflake.dim_cliente c
JOIN sandbox.demo_mv_snowflake.dim_cidade  ci ON ci.sk_cidade = c.sk_cidade
JOIN sandbox.demo_mv_snowflake.dim_estado  e  ON e.sk_estado  = ci.sk_estado
JOIN sandbox.demo_mv_snowflake.dim_regiao  r  ON r.sk_regiao  = e.sk_regiao;

-- 2.3 Produto (desnormalizado) ----------------------------------------
CREATE TABLE sandbox.demo_mv_star.dim_produto (
  sk_produto     INT NOT NULL,
  nome_produto   STRING,
  subcategoria   STRING,
  categoria      STRING,
  preco_lista    DECIMAL(10,2),
  custo_unitario DECIMAL(10,2),
  CONSTRAINT pk_produto PRIMARY KEY (sk_produto) RELY
) COMMENT 'Produtos com subcategoria e categoria embutidas (estrela)';

INSERT INTO sandbox.demo_mv_star.dim_produto
SELECT
  p.sk_produto, p.nome_produto, s.nome_subcategoria, c.nome_categoria,
  p.preco_lista, p.custo_unitario
FROM sandbox.demo_mv_snowflake.dim_produto      p
JOIN sandbox.demo_mv_snowflake.dim_subcategoria s ON s.sk_subcategoria = p.sk_subcategoria
JOIN sandbox.demo_mv_snowflake.dim_categoria    c ON c.sk_categoria    = s.sk_categoria;

-- 2.4 Loja (desnormalizada) -------------------------------------------
CREATE TABLE sandbox.demo_mv_star.dim_loja (
  sk_loja   INT NOT NULL,
  nome_loja STRING,
  canal     STRING,
  cidade    STRING,
  uf        STRING,
  regiao    STRING,
  CONSTRAINT pk_loja PRIMARY KEY (sk_loja) RELY
) COMMENT 'Lojas com a geografia embutida (estrela)';

INSERT INTO sandbox.demo_mv_star.dim_loja
SELECT l.sk_loja, l.nome_loja, l.canal, ci.nome_cidade, e.uf, r.nome_regiao
FROM sandbox.demo_mv_snowflake.dim_loja   l
JOIN sandbox.demo_mv_snowflake.dim_cidade ci ON ci.sk_cidade = l.sk_cidade
JOIN sandbox.demo_mv_snowflake.dim_estado e  ON e.sk_estado  = ci.sk_estado
JOIN sandbox.demo_mv_snowflake.dim_regiao r  ON r.sk_regiao  = e.sk_regiao;

-- 2.5 Fato de vendas (mesmos dados) -----------------------------------
CREATE TABLE sandbox.demo_mv_star.fato_vendas LIKE sandbox.demo_mv_snowflake.fato_vendas;
INSERT INTO sandbox.demo_mv_star.fato_vendas SELECT * FROM sandbox.demo_mv_snowflake.fato_vendas;
ALTER TABLE sandbox.demo_mv_star.fato_vendas ALTER COLUMN id_venda SET NOT NULL;
ALTER TABLE sandbox.demo_mv_star.fato_vendas ADD CONSTRAINT pk_fato_vendas    PRIMARY KEY (id_venda) RELY;
ALTER TABLE sandbox.demo_mv_star.fato_vendas ADD CONSTRAINT fk_vendas_data    FOREIGN KEY (sk_data)    REFERENCES sandbox.demo_mv_star.dim_data (sk_data);
ALTER TABLE sandbox.demo_mv_star.fato_vendas ADD CONSTRAINT fk_vendas_cliente FOREIGN KEY (sk_cliente) REFERENCES sandbox.demo_mv_star.dim_cliente (sk_cliente);
ALTER TABLE sandbox.demo_mv_star.fato_vendas ADD CONSTRAINT fk_vendas_produto FOREIGN KEY (sk_produto) REFERENCES sandbox.demo_mv_star.dim_produto (sk_produto);
ALTER TABLE sandbox.demo_mv_star.fato_vendas ADD CONSTRAINT fk_vendas_loja    FOREIGN KEY (sk_loja)    REFERENCES sandbox.demo_mv_star.dim_loja (sk_loja);
COMMENT ON TABLE sandbox.demo_mv_star.fato_vendas IS 'Uma linha por venda (item). Grão: venda';

-- 2.6 Fato de estoque diário (só na estrela) --------------------------
-- Tabela de SNAPSHOT: um retrato do estoque por dia e produto.
-- Estoque NÃO se soma no tempo (somar 30 dias de estoque não faz sentido),
-- então ela serve para a demo de window measure com semiadditive: last.
CREATE TABLE sandbox.demo_mv_star.fato_estoque_diario (
  sk_data     INT NOT NULL,
  sk_produto  INT NOT NULL,
  qtd_estoque INT COMMENT 'Unidades em estoque no fim do dia',
  CONSTRAINT pk_estoque PRIMARY KEY (sk_data, sk_produto) RELY,
  CONSTRAINT fk_estoque_data    FOREIGN KEY (sk_data)    REFERENCES sandbox.demo_mv_star.dim_data (sk_data),
  CONSTRAINT fk_estoque_produto FOREIGN KEY (sk_produto) REFERENCES sandbox.demo_mv_star.dim_produto (sk_produto)
) COMMENT 'Snapshot diário de estoque por produto (semi-aditivo)';

-- CROSS JOIN: todas as combinações dia x produto (1096 x 27 = 29.592 linhas).
INSERT INTO sandbox.demo_mv_star.fato_estoque_diario
SELECT d.sk_data, p.sk_produto, CAST(20 + pmod(hash(d.sk_data, p.sk_produto), 180) AS INT)
FROM sandbox.demo_mv_star.dim_data d
CROSS JOIN sandbox.demo_mv_star.dim_produto p;


-- =====================================================================
-- PARTE 3. CONFERÊNCIA DAS TABELAS
-- =====================================================================
-- Quantas linhas ficou cada tabela? (esperado entre parênteses)
SELECT 'snowflake.dim_regiao'        AS tabela, COUNT(*) AS linhas FROM sandbox.demo_mv_snowflake.dim_regiao        -- 5
UNION ALL SELECT 'snowflake.dim_estado',        COUNT(*) FROM sandbox.demo_mv_snowflake.dim_estado                  -- 13
UNION ALL SELECT 'snowflake.dim_cidade',        COUNT(*) FROM sandbox.demo_mv_snowflake.dim_cidade                  -- 15
UNION ALL SELECT 'snowflake.dim_cliente',       COUNT(*) FROM sandbox.demo_mv_snowflake.dim_cliente                 -- 2000
UNION ALL SELECT 'snowflake.dim_categoria',     COUNT(*) FROM sandbox.demo_mv_snowflake.dim_categoria               -- 4
UNION ALL SELECT 'snowflake.dim_subcategoria',  COUNT(*) FROM sandbox.demo_mv_snowflake.dim_subcategoria            -- 9
UNION ALL SELECT 'snowflake.dim_produto',       COUNT(*) FROM sandbox.demo_mv_snowflake.dim_produto                 -- 27
UNION ALL SELECT 'snowflake.dim_loja',          COUNT(*) FROM sandbox.demo_mv_snowflake.dim_loja                    -- 10
UNION ALL SELECT 'snowflake.dim_data',          COUNT(*) FROM sandbox.demo_mv_snowflake.dim_data                    -- 1096
UNION ALL SELECT 'snowflake.fato_vendas',       COUNT(*) FROM sandbox.demo_mv_snowflake.fato_vendas                 -- 200000
UNION ALL SELECT 'star.dim_cliente',            COUNT(*) FROM sandbox.demo_mv_star.dim_cliente                      -- 2000
UNION ALL SELECT 'star.dim_produto',            COUNT(*) FROM sandbox.demo_mv_star.dim_produto                      -- 27
UNION ALL SELECT 'star.dim_loja',               COUNT(*) FROM sandbox.demo_mv_star.dim_loja                         -- 10
UNION ALL SELECT 'star.dim_data',               COUNT(*) FROM sandbox.demo_mv_star.dim_data                         -- 1096
UNION ALL SELECT 'star.fato_vendas',            COUNT(*) FROM sandbox.demo_mv_star.fato_vendas                      -- 200000
UNION ALL SELECT 'star.fato_estoque_diario',    COUNT(*) FROM sandbox.demo_mv_star.fato_estoque_diario;             -- 29592

-- Fato sem dimensão correspondente (órfãos)? Esperado: 0.
-- LEFT JOIN mantém todas as vendas; onde a dimensão não casa, a coluna vem NULL.
SELECT COUNT(*) AS vendas_orfas
FROM sandbox.demo_mv_star.fato_vendas f
LEFT JOIN sandbox.demo_mv_star.dim_cliente c ON c.sk_cliente = f.sk_cliente
LEFT JOIN sandbox.demo_mv_star.dim_produto p ON p.sk_produto = f.sk_produto
LEFT JOIN sandbox.demo_mv_star.dim_data    d ON d.sk_data    = f.sk_data
WHERE c.sk_cliente IS NULL OR p.sk_produto IS NULL OR d.sk_data IS NULL;


-- =====================================================================
-- PARTE 4. METRIC VIEWS
-- =====================================================================
-- Sintaxe: CREATE OR REPLACE VIEW nome WITH METRICS LANGUAGE YAML AS $$ ... $$
--   WITH METRICS        -> é uma metric view, não uma view comum
--   LANGUAGE YAML       -> a definição vem em YAML
--   $$ ... $$           -> delimita o YAML (aspas e quebras de linha liberadas)
-- Dentro do YAML:
--   source              -> tabela fato (a "base" da view)
--   joins               -> dimensões; 'on' entre aspas porque o YAML pode ler on como booleano
--   source.coluna       -> coluna da fato; nome_do_join.coluna -> coluna da dimensão
--   fields              -> dimensões para agrupar/filtrar
--   measures            -> agregações; MEASURE(x) reaproveita outra medida
-- ---------------------------------------------------------------------

-- 4.1 Metric view sobre a ESTRELA: um nível de join -------------------
CREATE OR REPLACE VIEW sandbox.demo_mv_star.mv_vendas
WITH METRICS LANGUAGE YAML AS $$
version: 1.1
comment: "KPIs de vendas sobre o modelo estrela"
source: sandbox.demo_mv_star.fato_vendas

joins:
  - name: calendario
    source: sandbox.demo_mv_star.dim_data
    'on': source.sk_data = calendario.sk_data
  - name: cliente
    source: sandbox.demo_mv_star.dim_cliente
    'on': source.sk_cliente = cliente.sk_cliente
  - name: produto
    source: sandbox.demo_mv_star.dim_produto
    'on': source.sk_produto = produto.sk_produto
  - name: loja
    source: sandbox.demo_mv_star.dim_loja
    'on': source.sk_loja = loja.sk_loja

fields:
  - name: data_venda
    expr: calendario.data
  - name: mes
    expr: calendario.inicio_mes
    display_name: Mês
  - name: ano
    expr: calendario.ano
  - name: regiao_cliente
    expr: cliente.regiao
    display_name: Região do cliente
    synonyms: ['região', 'regiao']
  - name: uf_cliente
    expr: cliente.uf
  - name: segmento
    expr: cliente.segmento
  - name: categoria
    expr: produto.categoria
  - name: subcategoria
    expr: produto.subcategoria
  - name: canal
    expr: loja.canal
  - name: status
    expr: source.status

measures:
  - name: receita_liquida
    expr: SUM(source.valor_liquido) FILTER (WHERE source.status = 'CONCLUIDO')
    display_name: Receita líquida
    synonyms: ['receita', 'faturamento', 'vendas']
  - name: custo
    expr: SUM(source.custo_total) FILTER (WHERE source.status = 'CONCLUIDO')
  - name: qtd_vendas
    expr: COUNT(1) FILTER (WHERE source.status = 'CONCLUIDO')
    display_name: Quantidade de vendas
  - name: clientes_ativos
    expr: COUNT(DISTINCT source.sk_cliente) FILTER (WHERE source.status = 'CONCLUIDO')
  - name: ticket_medio
    expr: MEASURE(receita_liquida) / MEASURE(qtd_vendas)
    display_name: Ticket médio
  - name: margem_bruta_pct
    expr: (MEASURE(receita_liquida) - MEASURE(custo)) / MEASURE(receita_liquida)
  - name: taxa_cancelamento
    expr: COUNT(1) FILTER (WHERE source.status = 'CANCELADO') / COUNT(1)
  - name: receita_mes
    expr: SUM(source.valor_liquido) FILTER (WHERE source.status = 'CONCLUIDO')
    window:
      - order: mes
        range: current
  - name: receita_mes_ano_anterior
    expr: SUM(source.valor_liquido) FILTER (WHERE source.status = 'CONCLUIDO')
    window:
      - order: mes
        range: current
        offset: -12 month
  - name: crescimento_yoy
    expr: (MEASURE(receita_mes) - MEASURE(receita_mes_ano_anterior)) / NULLIF(MEASURE(receita_mes_ano_anterior), 0)
  - name: receita_acumulada
    expr: SUM(source.valor_liquido) FILTER (WHERE source.status = 'CONCLUIDO')
    window:
      - order: mes
        range: cumulative
$$;

-- 4.2 Metric view sobre o FLOCO DE NEVE: joins aninhados ---------------
-- Repare: para chegar na região, o caminho é cliente -> cidade -> estado -> regiao.
-- Cada join filho fica DENTRO do pai (chave joins aninhada), e a coluna é
-- referenciada pelo caminho completo: cliente.cidade.estado.regiao.nome_regiao
CREATE OR REPLACE VIEW sandbox.demo_mv_snowflake.mv_vendas
WITH METRICS LANGUAGE YAML AS $$
version: 1.1
comment: "KPIs de vendas sobre o modelo floco de neve"
source: sandbox.demo_mv_snowflake.fato_vendas

joins:
  - name: calendario
    source: sandbox.demo_mv_snowflake.dim_data
    'on': source.sk_data = calendario.sk_data
  - name: cliente
    source: sandbox.demo_mv_snowflake.dim_cliente
    'on': source.sk_cliente = cliente.sk_cliente
    joins:
      - name: cidade
        source: sandbox.demo_mv_snowflake.dim_cidade
        'on': cliente.sk_cidade = cidade.sk_cidade
        joins:
          - name: estado
            source: sandbox.demo_mv_snowflake.dim_estado
            'on': cidade.sk_estado = estado.sk_estado
            joins:
              - name: regiao
                source: sandbox.demo_mv_snowflake.dim_regiao
                'on': estado.sk_regiao = regiao.sk_regiao
  - name: produto
    source: sandbox.demo_mv_snowflake.dim_produto
    'on': source.sk_produto = produto.sk_produto
    joins:
      - name: subcategoria
        source: sandbox.demo_mv_snowflake.dim_subcategoria
        'on': produto.sk_subcategoria = subcategoria.sk_subcategoria
        joins:
          - name: categoria
            source: sandbox.demo_mv_snowflake.dim_categoria
            'on': subcategoria.sk_categoria = categoria.sk_categoria
  - name: loja
    source: sandbox.demo_mv_snowflake.dim_loja
    'on': source.sk_loja = loja.sk_loja

fields:
  - name: mes
    expr: calendario.inicio_mes
  - name: ano
    expr: calendario.ano
  - name: regiao_cliente
    expr: cliente.cidade.estado.regiao.nome_regiao
  - name: uf_cliente
    expr: cliente.cidade.estado.uf
  - name: segmento
    expr: cliente.segmento
  - name: categoria
    expr: produto.subcategoria.categoria.nome_categoria
  - name: subcategoria
    expr: produto.subcategoria.nome_subcategoria
  - name: canal
    expr: loja.canal

measures:
  - name: receita_liquida
    expr: SUM(source.valor_liquido) FILTER (WHERE source.status = 'CONCLUIDO')
  - name: qtd_vendas
    expr: COUNT(1) FILTER (WHERE source.status = 'CONCLUIDO')
  - name: ticket_medio
    expr: MEASURE(receita_liquida) / MEASURE(qtd_vendas)
$$;

-- 4.3 Metric view de ESTOQUE: medida semi-aditiva ---------------------
-- semiadditive: last -> quando a consulta agrupa por mês (e não por dia),
-- pega o estoque do ÚLTIMO dia do mês em vez de somar os 30 dias.
CREATE OR REPLACE VIEW sandbox.demo_mv_star.mv_estoque
WITH METRICS LANGUAGE YAML AS $$
version: 1.1
comment: "Estoque de fim de período por produto"
source: sandbox.demo_mv_star.fato_estoque_diario

joins:
  - name: calendario
    source: sandbox.demo_mv_star.dim_data
    'on': source.sk_data = calendario.sk_data
  - name: produto
    source: sandbox.demo_mv_star.dim_produto
    'on': source.sk_produto = produto.sk_produto

fields:
  - name: data_estoque
    expr: calendario.data
  - name: mes
    expr: calendario.inicio_mes
  - name: categoria
    expr: produto.categoria

measures:
  - name: estoque_fim_periodo
    expr: SUM(source.qtd_estoque)
    window:
      - order: data_estoque
        range: current
        semiadditive: last
  - name: estoque_somado_errado
    expr: SUM(source.qtd_estoque)
$$;


-- =====================================================================
-- PARTE 5. CONSULTAS DE DEMO E TESTE
-- =====================================================================

-- 5.1 Estrela x floco de neve: os números TÊM que bater ----------------
--   UNION ALL empilha os dois resultados; a coluna "modelo" diz de onde veio.
SELECT 'estrela' AS modelo, regiao_cliente,
       MEASURE(receita_liquida) AS receita, MEASURE(ticket_medio) AS ticket
FROM sandbox.demo_mv_star.mv_vendas
GROUP BY ALL
UNION ALL
SELECT 'floco de neve', regiao_cliente,
       MEASURE(receita_liquida), MEASURE(ticket_medio)
FROM sandbox.demo_mv_snowflake.mv_vendas
GROUP BY ALL
ORDER BY regiao_cliente, modelo;

-- 5.2 O erro da média das médias ---------------------------------------
--   media_das_medias: média simples dos tickets de cada segmento (errado)
--   ticket_correto:   receita total / vendas totais, calculado pela metric view
WITH por_segmento AS (
  SELECT segmento, MEASURE(ticket_medio) AS ticket
  FROM sandbox.demo_mv_star.mv_vendas
  GROUP BY ALL
)
SELECT
  (SELECT AVG(ticket) FROM por_segmento)                           AS media_das_medias,
  (SELECT MEASURE(ticket_medio) FROM sandbox.demo_mv_star.mv_vendas) AS ticket_correto;

-- 5.3 Mesma métrica, agrupamentos diferentes, nenhuma view nova -------
SELECT categoria, canal, MEASURE(receita_liquida) AS receita, MEASURE(margem_bruta_pct) AS margem
FROM sandbox.demo_mv_star.mv_vendas
GROUP BY ALL
ORDER BY receita DESC;

-- 5.4 Crescimento ano contra ano (window measure com offset) ----------
-- Os meses de 2023 vêm com ano anterior NULL (não há dados de 2022): é esperado.
-- Evite WHERE por ano aqui: o filtro pode tirar da conta o ano anterior que a janela precisa.
SELECT mes,
       MEASURE(receita_mes)              AS receita,
       MEASURE(receita_mes_ano_anterior) AS receita_ano_anterior,
       MEASURE(crescimento_yoy)          AS crescimento
FROM sandbox.demo_mv_star.mv_vendas
GROUP BY ALL
ORDER BY mes;

-- 5.5 Receita acumulada no ano (window cumulative) --------------------
SELECT mes, MEASURE(receita_acumulada) AS receita_acumulada
FROM sandbox.demo_mv_star.mv_vendas
GROUP BY ALL
ORDER BY mes;

-- 5.6 Semi-aditivo: estoque do fim do mês x soma errada ---------------
SELECT mes, categoria,
       MEASURE(estoque_fim_periodo)   AS estoque_fim_do_mes,
       MEASURE(estoque_somado_errado) AS soma_dos_dias_errada
FROM sandbox.demo_mv_star.mv_estoque
WHERE mes >= DATE'2025-01-01'
GROUP BY ALL
ORDER BY mes, categoria;

-- 5.7 Taxa de cancelamento por canal ----------------------------------
SELECT canal, MEASURE(taxa_cancelamento) AS taxa_cancelamento
FROM sandbox.demo_mv_star.mv_vendas
GROUP BY ALL;

-- 5.8 Ver a definição YAML registrada ---------------------------------
DESCRIBE TABLE EXTENDED sandbox.demo_mv_star.mv_vendas AS JSON;


-- =====================================================================
-- LIMPEZA (quando terminar as demos, tire o comentário e rode)
-- =====================================================================
-- DROP SCHEMA IF EXISTS sandbox.demo_mv_star CASCADE;
-- DROP SCHEMA IF EXISTS sandbox.demo_mv_snowflake CASCADE;
