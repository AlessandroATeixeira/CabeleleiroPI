DROP DATABASE IF EXISTS bd_cabeleireiro;
CREATE DATABASE bd_cabeleireiro
CHARACTER SET utf8mb4
COLLATE utf8mb4_unicode_ci;

USE bd_cabeleireiro;

-- =========================================================
-- TABELAS
-- Os codigos sao informados manualmente; nao usam AUTO_INCREMENT
-- (exceto servicos e caixa, que usam AUTO_INCREMENT).
-- =========================================================

CREATE TABLE cliente (
    cod_cliente INT PRIMARY KEY,
    c_nome VARCHAR(100) NOT NULL,
    c_telefone CHAR(11) NOT NULL
);

CREATE TABLE produto (
    cod_produto INT PRIMARY KEY,
    nome_prod VARCHAR(60) NOT NULL,
    valorBruto DECIMAL(10,2) NOT NULL,
    valorDeVenda DECIMAL(10,2) NOT NULL,
    estoque INT NOT NULL DEFAULT 0,
    CONSTRAINT chk_produto_valorB CHECK (valorBruto >= 0),
    CONSTRAINT chk_produto_valorV CHECK (valorDeVenda >= 0),
    CONSTRAINT chk_produto_estoque CHECK (estoque >= 0)
);

CREATE TABLE pedido (
    cod_pedido INT PRIMARY KEY,
    data_pedido DATE NOT NULL,
    cod_cliente INT NOT NULL,
    CONSTRAINT fk_pedido_cliente
        FOREIGN KEY (cod_cliente) REFERENCES cliente(cod_cliente)
);

CREATE TABLE item (
    cod_item INT PRIMARY KEY,
    cod_pedido INT NOT NULL,
    cod_produto INT NOT NULL,
    quantidade INT NOT NULL,
    valor_total DECIMAL(10,2) NOT NULL,
    CONSTRAINT chk_item_quantidade CHECK (quantidade > 0),
    CONSTRAINT chk_item_total CHECK (valor_total >= 0),
    CONSTRAINT fk_item_pedidos
        FOREIGN KEY (cod_pedido) REFERENCES pedido(cod_pedido),
    CONSTRAINT fk_item_produto
        FOREIGN KEY (cod_produto) REFERENCES produto(cod_produto)
);

CREATE TABLE servicos (
    id_servico INT PRIMARY KEY AUTO_INCREMENT,
    nm_servico VARCHAR(100) NOT NULL,
    vl_valor DECIMAL(10,2) NOT NULL,
    CONSTRAINT chk_servico_valor CHECK (vl_valor > 0)
);

CREATE TABLE agendamento (
    cod_agendamento INT PRIMARY KEY,
    cod_cliente INT NOT NULL,
    id_servico INT NOT NULL,
    data_agendamento DATE NOT NULL,
    horario TIME NOT NULL,
    CONSTRAINT fk_agendamento_cliente
        FOREIGN KEY (cod_cliente) REFERENCES cliente(cod_cliente),
    CONSTRAINT fk_agendamento_servico
        FOREIGN KEY (id_servico) REFERENCES servicos(id_servico)
);

CREATE TABLE caixa (
    cod_mov INT AUTO_INCREMENT PRIMARY KEY,
    data_hora DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
    tipo VARCHAR(7) NOT NULL,
    origem VARCHAR(10) NOT NULL,
    cod_produto INT NULL,
    id_servico INT NULL,
    cod_agendamento INT NULL,
    quantidade INT NULL,
    descricao VARCHAR(120) NOT NULL,
    valor DECIMAL(10,2) NOT NULL,
    CONSTRAINT chk_caixa_tipo CHECK (tipo IN ('ENTRADA','SAIDA')),
    CONSTRAINT chk_caixa_origem CHECK (origem IN ('PRODUTO','SERVICO')),
    CONSTRAINT chk_caixa_valor CHECK (valor > 0),
    CONSTRAINT chk_caixa_qtd CHECK (quantidade IS NULL OR quantidade > 0),
    CONSTRAINT fk_caixa_produto FOREIGN KEY (cod_produto) REFERENCES produto(cod_produto),
    CONSTRAINT fk_caixa_servico FOREIGN KEY (id_servico) REFERENCES servicos(id_servico),
    CONSTRAINT fk_caixa_agendamento FOREIGN KEY (cod_agendamento) REFERENCES agendamento(cod_agendamento),
    CONSTRAINT uq_caixa_agendamento UNIQUE (cod_agendamento)
);

-- =========================================================
-- TRIGGERS DE PROTECAO E REGRAS DE NEGOCIO
-- Blindam o banco independente de o acesso vir do Java ou direto via SQL.
-- =========================================================

DELIMITER $$

-- 1) PRODUTO: impede venda com prejuizo (valorDeVenda menor que valorBruto)
CREATE TRIGGER trg_produto_bi_preco
BEFORE INSERT ON produto
FOR EACH ROW
BEGIN
    IF NEW.valorDeVenda < NEW.valorBruto THEN
        SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT = 'O valor de venda nao pode ser menor que o valor bruto de custo';
    END IF;
END$$

CREATE TRIGGER trg_produto_bu_preco
BEFORE UPDATE ON produto
FOR EACH ROW
BEGIN
    IF NEW.valorDeVenda < NEW.valorBruto THEN
        SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT = 'O valor de venda nao pode ser menor que o valor bruto de custo';
    END IF;
END$$

-- 2) CLIENTE: impede telefone duplicado entre clientes diferentes
CREATE TRIGGER trg_cliente_bi_telefone
BEFORE INSERT ON cliente
FOR EACH ROW
BEGIN
    IF EXISTS (SELECT 1 FROM cliente WHERE c_telefone = NEW.c_telefone) THEN
        SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT = 'Ja existe um cliente cadastrado com este telefone, nao permitido.';
    END IF;
END$$

CREATE TRIGGER trg_cliente_bu_telefone
BEFORE UPDATE ON cliente
FOR EACH ROW
BEGIN
    IF EXISTS (
        SELECT 1 FROM cliente
        WHERE c_telefone = NEW.c_telefone
          AND cod_cliente <> NEW.cod_cliente
    ) THEN
        SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT = 'Ja existe outro cliente cadastrado com este telefone';
    END IF;
END$$

-- 3) AGENDAMENTO: impede agendar no passado, impede conflito de horario
--    (intervalo minimo de 30 min entre atendimentos) e protege agendamentos ja faturados
CREATE TRIGGER trg_agendamento_bi_regras
BEFORE INSERT ON agendamento
FOR EACH ROW
BEGIN
    IF NEW.data_agendamento < CURDATE()
       OR (NEW.data_agendamento = CURDATE() AND NEW.horario < CURTIME()) THEN
        SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT = 'Nao e possivel agendar em data ou horario retroativo';
    END IF;

    IF EXISTS (
        SELECT 1 FROM agendamento
        WHERE data_agendamento = NEW.data_agendamento
          AND ABS(TIMESTAMPDIFF(MINUTE, horario, NEW.horario)) < 30
    ) THEN
        SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT = 'Conflito de agenda: ja existe atendimento em intervalo menor que 30 minutos';
    END IF;
END$$

CREATE TRIGGER trg_agendamento_bu_regras
BEFORE UPDATE ON agendamento
FOR EACH ROW
BEGIN
    IF EXISTS (SELECT 1 FROM caixa WHERE cod_agendamento = OLD.cod_agendamento) THEN
        SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT = 'Nao e permitido alterar um agendamento ja faturado no caixa';
    END IF;

    IF NEW.data_agendamento < CURDATE()
       OR (NEW.data_agendamento = CURDATE() AND NEW.horario < CURTIME()) THEN
        SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT = 'Nao e possivel reagendar para data ou horario retroativo';
    END IF;

    IF EXISTS (
        SELECT 1 FROM agendamento
        WHERE data_agendamento = NEW.data_agendamento
          AND cod_agendamento <> NEW.cod_agendamento
          AND ABS(TIMESTAMPDIFF(MINUTE, horario, NEW.horario)) < 30
    ) THEN
        SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT = 'Conflito de agenda: ja existe atendimento em intervalo menor que 30 minutos';
    END IF;
END$$

-- 4) ITEM DE PEDIDO: garante calculo do valor_total e baixa/devolve/ajusta estoque automaticamente
CREATE TRIGGER trg_item_bi_estoque
BEFORE INSERT ON item
FOR EACH ROW
BEGIN
    DECLARE v_estoque INT;
    DECLARE v_preco DECIMAL(10,2);

    SELECT estoque, valorDeVenda INTO v_estoque, v_preco
    FROM produto
    WHERE cod_produto = NEW.cod_produto
    FOR UPDATE;

    IF v_estoque < NEW.quantidade THEN
        SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT = 'Estoque insuficiente para adicionar este item ao pedido';
    END IF;

    SET NEW.valor_total = v_preco * NEW.quantidade;

    UPDATE produto
    SET estoque = estoque - NEW.quantidade
    WHERE cod_produto = NEW.cod_produto;
END$$

CREATE TRIGGER trg_item_bu_estoque
BEFORE UPDATE ON item
FOR EACH ROW
BEGIN
    DECLARE v_estoque INT;
    DECLARE v_preco DECIMAL(10,2);
    DECLARE v_diff INT;

    IF NEW.cod_produto <> OLD.cod_produto THEN
        SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT = 'Nao e permitido trocar o produto de um item ja lancado; exclua e insira novamente';
    END IF;

    SET v_diff = NEW.quantidade - OLD.quantidade;

    SELECT estoque, valorDeVenda INTO v_estoque, v_preco
    FROM produto
    WHERE cod_produto = NEW.cod_produto
    FOR UPDATE;

    IF v_diff > 0 AND v_estoque < v_diff THEN
        SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT = 'Estoque insuficiente para aumentar a quantidade do item';
    END IF;

    SET NEW.valor_total = v_preco * NEW.quantidade;

    UPDATE produto
    SET estoque = estoque - v_diff
    WHERE cod_produto = NEW.cod_produto;
END$$

CREATE TRIGGER trg_item_ad_estoque
AFTER DELETE ON item
FOR EACH ROW
BEGIN
    UPDATE produto
    SET estoque = estoque + OLD.quantidade
    WHERE cod_produto = OLD.cod_produto;
END$$

-- 5) CAIXA: garante integridade contabil (impede alterar ou apagar lancamentos ja feitos
--    e impede lancar servico antes da data do agendamento)
CREATE TRIGGER trg_caixa_bi_validacao
BEFORE INSERT ON caixa
FOR EACH ROW
BEGIN
    DECLARE v_data_ag DATE;

    IF NEW.origem = 'SERVICO' AND NEW.tipo = 'SAIDA' THEN
        SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT = 'Nao e permitido registrar SAIDA financeira vinculada a um servico';
    END IF;

    IF NEW.origem = 'SERVICO' AND NEW.cod_agendamento IS NOT NULL THEN
        SELECT data_agendamento INTO v_data_ag
        FROM agendamento
        WHERE cod_agendamento = NEW.cod_agendamento;

        IF v_data_ag > CURDATE() THEN
            SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Nao e possivel faturar no caixa um agendamento de data futura';
        END IF;
    END IF;
END$$

CREATE TRIGGER trg_caixa_bu_imutavel
BEFORE UPDATE ON caixa
FOR EACH ROW
BEGIN
    SIGNAL SQLSTATE '45000'
    SET MESSAGE_TEXT = 'Lancamentos do caixa sao imutaveis e nao podem ser editados';
END$$

CREATE TRIGGER trg_caixa_bd_imutavel
BEFORE DELETE ON caixa
FOR EACH ROW
BEGIN
    SIGNAL SQLSTATE '45000'
    SET MESSAGE_TEXT = 'Lancamentos do caixa nao podem ser excluidos; registre um estorno';
END$$

-- =========================================================
-- PROCEDURES: CLIENTE
-- =========================================================

CREATE PROCEDURE proc_ins_cliente(
    IN p_cod INT,
    IN p_nome VARCHAR(100),
    IN p_telefone CHAR(11)
)
BEGIN
    IF p_cod IS NULL OR p_cod <= 0 THEN
        SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT = 'O codigo do cliente deve ser maior que zero';
    END IF;

    IF p_nome IS NULL OR TRIM(p_nome) = '' THEN
        SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT = 'O nome do cliente e obrigatorio';
    END IF;

    IF p_telefone IS NULL OR CHAR_LENGTH(p_telefone) <> 11
    OR p_telefone NOT REGEXP '^[0-9]{11}$' THEN
        SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT = 'O telefone deve conter 11 digitos, incluindo DDD';
    END IF;

    INSERT INTO cliente (cod_cliente, c_nome, c_telefone)
    VALUES (p_cod, TRIM(p_nome), p_telefone);
END$$

CREATE PROCEDURE proc_upd_cliente(
    IN p_cod INT,
    IN p_nome VARCHAR(100),
    IN p_telefone CHAR(11)
)
BEGIN
    IF NOT EXISTS (SELECT 1 FROM cliente WHERE cod_cliente = p_cod) THEN
        SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT = 'Cliente nao encontrado';
    END IF;

    IF p_nome IS NULL OR TRIM(p_nome) = '' THEN
        SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT = 'O nome do cliente e obrigatorio';
    END IF;

    IF p_telefone IS NULL OR CHAR_LENGTH(p_telefone) <> 11
    OR p_telefone NOT REGEXP '^[0-9]{11}$' THEN
        SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT = 'O telefone deve conter 11 digitos, incluindo DDD';
    END IF;

    UPDATE cliente
    SET c_nome = TRIM(p_nome), c_telefone = p_telefone
    WHERE cod_cliente = p_cod;
END$$

CREATE PROCEDURE proc_del_cliente(IN p_cod INT)
BEGIN
    IF NOT EXISTS (SELECT 1 FROM cliente WHERE cod_cliente = p_cod) THEN
        SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT = 'Cliente nao encontrado';
    END IF;

    IF EXISTS (SELECT 1 FROM pedido WHERE cod_cliente = p_cod) THEN
        SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT = 'Cliente possui pedidos associados';
    END IF;

    IF EXISTS (SELECT 1 FROM agendamento WHERE cod_cliente = p_cod) THEN
        SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT = 'Cliente possui agendamentos associados';
    END IF;

    DELETE FROM cliente WHERE cod_cliente = p_cod;
END$$

CREATE PROCEDURE proc_selc_clientes()
BEGIN
    SELECT cod_cliente, c_nome, c_telefone
    FROM cliente
    ORDER BY cod_cliente;
END$$

-- =========================================================
-- PROCEDURES: SERVICO
-- =========================================================

CREATE PROCEDURE proc_ins_servico(
    IN p_nome VARCHAR(100),
    IN p_valor DECIMAL(10,2)
)
BEGIN
    IF p_nome IS NULL OR TRIM(p_nome) = '' THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'O nome do servico e obrigatorio';
    END IF;
    IF p_valor IS NULL OR p_valor <= 0 THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'O valor do servico deve ser maior que zero';
    END IF;

    INSERT INTO servicos (nm_servico, vl_valor)
    VALUES (TRIM(p_nome), p_valor);
END$$

CREATE PROCEDURE proc_upd_servico(
    IN p_id INT,
    IN p_nome VARCHAR(100),
    IN p_valor DECIMAL(10,2)
)
BEGIN
    IF NOT EXISTS (SELECT 1 FROM servicos WHERE id_servico = p_id) THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Servico nao encontrado';
    END IF;
    IF p_nome IS NULL OR TRIM(p_nome) = '' THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'O nome do servico e obrigatorio';
    END IF;
    IF p_valor IS NULL OR p_valor <= 0 THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'O valor do servico deve ser maior que zero';
    END IF;

    UPDATE servicos
    SET nm_servico = TRIM(p_nome), vl_valor = p_valor
    WHERE id_servico = p_id;
END$$

CREATE PROCEDURE proc_del_servico(IN p_id INT)
BEGIN
    IF NOT EXISTS (SELECT 1 FROM servicos WHERE id_servico = p_id) THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Servico nao encontrado';
    END IF;
    IF EXISTS (SELECT 1 FROM caixa WHERE id_servico = p_id) THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Servico possui movimentacoes de caixa';
    END IF;
    IF EXISTS (SELECT 1 FROM agendamento WHERE id_servico = p_id) THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Servico possui agendamentos associados';
    END IF;

    DELETE FROM servicos WHERE id_servico = p_id;
END$$

CREATE PROCEDURE proc_selc_servico()
BEGIN
    SELECT id_servico, nm_servico, vl_valor
    FROM servicos
    ORDER BY id_servico;
END$$

-- =========================================================
-- PROCEDURES: PRODUTO
-- =========================================================

CREATE PROCEDURE proc_ins_produto(
    IN p_cod INT,
    IN p_nome VARCHAR(60),
    IN p_valorB DECIMAL(10,2),
    IN p_valorV DECIMAL(10,2),
    IN p_estoque INT
)
BEGIN
    IF p_cod IS NULL OR p_cod <= 0 THEN
        SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT = 'O codigo do produto deve ser maior que zero';
    END IF;

    IF p_nome IS NULL OR TRIM(p_nome) = '' THEN
        SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT = 'O nome do produto e obrigatorio';
    END IF;

    IF p_valorB IS NULL OR p_valorB < 0 OR p_valorV IS NULL OR p_valorV < 0 OR p_estoque IS NULL OR p_estoque < 0 THEN
        SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT = 'Valor e estoque devem ser zero ou positivos';
    END IF;

    INSERT INTO produto (cod_produto, nome_prod, valorBruto, valorDeVenda, estoque)
    VALUES (p_cod, TRIM(p_nome), p_valorB, p_valorV, p_estoque);
END$$

CREATE PROCEDURE proc_upd_produto(
    IN p_cod INT,
    IN p_nome VARCHAR(60),
    IN p_valorB DECIMAL(10,2),
    IN p_valorV DECIMAL(10,2),
    IN p_estoque INT
)
BEGIN
    IF NOT EXISTS (SELECT 1 FROM produto WHERE cod_produto = p_cod) THEN
        SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT = 'Produto nao encontrado';
    END IF;

    IF p_nome IS NULL OR TRIM(p_nome) = '' THEN
        SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT = 'O nome do produto e obrigatorio';
    END IF;

    IF p_valorB IS NULL OR p_valorB < 0 OR p_valorV IS NULL OR p_valorV < 0 OR p_estoque IS NULL OR p_estoque < 0 THEN
        SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT = 'Valor e estoque devem ser zero ou positivos';
    END IF;

    UPDATE produto
    SET nome_prod = TRIM(p_nome), valorBruto = p_valorB, valorDeVenda = p_valorV, estoque = p_estoque
    WHERE cod_produto = p_cod;
END$$

CREATE PROCEDURE proc_del_produto(IN p_cod INT)
BEGIN
    IF NOT EXISTS (SELECT 1 FROM produto WHERE cod_produto = p_cod) THEN
        SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT = 'Produto nao encontrado';
    END IF;

    IF EXISTS (SELECT 1 FROM item WHERE cod_produto = p_cod) THEN
        SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT = 'Produto possui itens associados';
    END IF;

    IF EXISTS (SELECT 1 FROM caixa WHERE cod_produto = p_cod) THEN
        SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT = 'Produto possui movimentacoes de caixa';
    END IF;

    DELETE FROM produto WHERE cod_produto = p_cod;
END$$

CREATE PROCEDURE proc_selc_produtos()
BEGIN
    SELECT cod_produto, nome_prod, valorBruto, valorDeVenda, estoque
    FROM produto
    ORDER BY cod_produto;
END$$

-- =========================================================
-- PROCEDURES: PEDIDO
-- =========================================================

CREATE PROCEDURE proc_ins_pedido(
    IN p_cod INT,
    IN p_data DATE,
    IN p_cliente INT
)
BEGIN
    IF p_cod IS NULL OR p_cod <= 0 THEN
        SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT = 'O codigo do pedido deve ser maior que zero';
    END IF;

    IF p_data IS NULL THEN
        SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT = 'A data do pedido e obrigatoria';
    END IF;

    IF NOT EXISTS (SELECT 1 FROM cliente WHERE cod_cliente = p_cliente) THEN
        SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT = 'Cliente nao encontrado';
    END IF;

    INSERT INTO pedido (cod_pedido, data_pedido, cod_cliente)
    VALUES (p_cod, p_data, p_cliente);
END$$

CREATE PROCEDURE proc_upd_pedido(
    IN p_cod INT,
    IN p_data DATE,
    IN p_cliente INT
)
BEGIN
    IF NOT EXISTS (SELECT 1 FROM pedido WHERE cod_pedido = p_cod) THEN
        SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT = 'Pedido nao encontrado';
    END IF;

    IF p_data IS NULL THEN
        SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT = 'A data do pedido e obrigatoria';
    END IF;

    IF NOT EXISTS (SELECT 1 FROM cliente WHERE cod_cliente = p_cliente) THEN
        SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT = 'Cliente nao encontrado';
    END IF;

    UPDATE pedido
    SET data_pedido = p_data, cod_cliente = p_cliente
    WHERE cod_pedido = p_cod;
END$$

CREATE PROCEDURE proc_del_pedido(IN p_cod INT)
BEGIN
    IF NOT EXISTS (SELECT 1 FROM pedido WHERE cod_pedido = p_cod) THEN
        SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT = 'Pedido nao encontrado';
    END IF;

    IF EXISTS (SELECT 1 FROM item WHERE cod_pedido = p_cod) THEN
        SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT = 'Pedido possui itens associados';
    END IF;

    DELETE FROM pedido WHERE cod_pedido = p_cod;
END$$

CREATE PROCEDURE proc_selc_pedido()
BEGIN
    SELECT pe.cod_pedido, pe.data_pedido,
           c.cod_cliente, c.c_nome, c.c_telefone
    FROM pedido pe
    INNER JOIN cliente c ON c.cod_cliente = pe.cod_cliente
    ORDER BY pe.cod_pedido;
END$$

-- =========================================================
-- PROCEDURES: ITEM
-- =========================================================

CREATE PROCEDURE proc_ins_item(
    IN p_cod_item INT,
    IN p_cod_pedido INT,
    IN p_cod_produto INT,
    IN p_quantidade INT
)
BEGIN
    DECLARE v_valor DECIMAL(10,2);

    IF p_cod_item IS NULL OR p_cod_item <= 0 THEN
        SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT = 'O codigo do item deve ser maior que zero';
    END IF;

    IF p_quantidade IS NULL OR p_quantidade <= 0 THEN
        SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT = 'A quantidade deve ser maior que zero';
    END IF;

    SELECT valorDeVenda INTO v_valor
    FROM produto WHERE cod_produto = p_cod_produto;

    IF v_valor IS NULL THEN
        SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT = 'Produto nao encontrado';
    END IF;

    IF NOT EXISTS (SELECT 1 FROM pedido WHERE cod_pedido = p_cod_pedido) THEN
        SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT = 'Pedido nao encontrado';
    END IF;

    INSERT INTO item (cod_item, cod_pedido, cod_produto, quantidade, valor_total)
    VALUES (p_cod_item, p_cod_pedido, p_cod_produto, p_quantidade, v_valor * p_quantidade);
END$$

CREATE PROCEDURE proc_upd_item(
    IN p_cod_item INT,
    IN p_quantidade INT
)
BEGIN
    DECLARE v_valor DECIMAL(10,2);

    IF p_quantidade IS NULL OR p_quantidade <= 0 THEN
        SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT = 'A quantidade deve ser maior que zero';
    END IF;

    IF NOT EXISTS (SELECT 1 FROM item WHERE cod_item = p_cod_item) THEN
        SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT = 'Item nao encontrado';
    END IF;

    SELECT p.valorDeVenda INTO v_valor
    FROM produto p
    INNER JOIN item i ON i.cod_produto = p.cod_produto
    WHERE i.cod_item = p_cod_item;

    UPDATE item
    SET quantidade = p_quantidade, valor_total = v_valor * p_quantidade
    WHERE cod_item = p_cod_item;
END$$

CREATE PROCEDURE proc_del_item(IN p_cod_item INT)
BEGIN
    IF NOT EXISTS (SELECT 1 FROM item WHERE cod_item = p_cod_item) THEN
        SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT = 'Item nao encontrado';
    END IF;

    DELETE FROM item WHERE cod_item = p_cod_item;
END$$

CREATE PROCEDURE proc_selc_item(IN p_cod_pedido INT)
BEGIN
    SELECT i.cod_item, i.cod_pedido, p.cod_produto, p.nome_prod,
           p.valorDeVenda, i.quantidade, i.valor_total
    FROM item i
    INNER JOIN produto p ON p.cod_produto = i.cod_produto
    WHERE i.cod_pedido = p_cod_pedido
    ORDER BY i.cod_item;
END$$

-- =========================================================
-- PROCEDURES: AGENDAMENTO
-- =========================================================

CREATE PROCEDURE proc_ins_agendamento(
    IN p_cod INT,
    IN p_cliente INT,
    IN p_id_servico INT,
    IN p_data DATE,
    IN p_horario TIME
)
BEGIN
    IF p_cod IS NULL OR p_cod <= 0 THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'O codigo do agendamento deve ser maior que zero';
    END IF;
    IF p_cliente IS NULL OR NOT EXISTS (SELECT 1 FROM cliente WHERE cod_cliente = p_cliente) THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Cliente nao encontrado';
    END IF;
    IF p_id_servico IS NULL OR NOT EXISTS (SELECT 1 FROM servicos WHERE id_servico = p_id_servico) THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Selecione um servico cadastrado';
    END IF;
    IF p_data IS NULL OR p_horario IS NULL THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Data e horario sao obrigatorios';
    END IF;

    INSERT INTO agendamento (cod_agendamento, cod_cliente, id_servico, data_agendamento, horario)
    VALUES (p_cod, p_cliente, p_id_servico, p_data, p_horario);
END$$

CREATE PROCEDURE proc_selc_agendamentos()
BEGIN
    SELECT a.cod_agendamento, a.cod_cliente, c.c_nome AS cliente,
           a.id_servico, s.nm_servico AS servico, s.vl_valor AS valor_servico,
           a.data_agendamento, a.horario
    FROM agendamento a
    INNER JOIN cliente c ON c.cod_cliente = a.cod_cliente
    INNER JOIN servicos s ON s.id_servico = a.id_servico
    ORDER BY a.data_agendamento, a.horario;
END$$

CREATE PROCEDURE proc_selc_agendamentos_disponiveis_caixa()
BEGIN
    SELECT
        a.cod_agendamento,
        a.cod_cliente,
        c.c_nome AS cliente,
        a.id_servico,
        s.nm_servico AS servico,
        s.vl_valor AS valor_servico,
        a.data_agendamento,
        a.horario
    FROM agendamento a
    INNER JOIN cliente c
        ON c.cod_cliente = a.cod_cliente
    INNER JOIN servicos s
        ON s.id_servico = a.id_servico
    WHERE NOT EXISTS (
        SELECT 1
        FROM caixa cx
        WHERE cx.cod_agendamento = a.cod_agendamento
    )
    ORDER BY
        a.data_agendamento,
        a.horario;
END$$

CREATE PROCEDURE proc_upd_agendamento(
    IN p_cod INT,
    IN p_cliente INT,
    IN p_id_servico INT,
    IN p_data DATE,
    IN p_horario TIME
)
BEGIN
    IF NOT EXISTS (SELECT 1 FROM agendamento WHERE cod_agendamento = p_cod) THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Agendamento nao encontrado';
    END IF;
    IF p_cliente IS NULL OR NOT EXISTS (SELECT 1 FROM cliente WHERE cod_cliente = p_cliente) THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Cliente nao encontrado';
    END IF;
    IF p_id_servico IS NULL OR NOT EXISTS (SELECT 1 FROM servicos WHERE id_servico = p_id_servico) THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Selecione um servico cadastrado';
    END IF;
    IF p_data IS NULL OR p_horario IS NULL THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Data e horario sao obrigatorios';
    END IF;

    UPDATE agendamento
    SET cod_cliente = p_cliente, id_servico = p_id_servico,
        data_agendamento = p_data, horario = p_horario
    WHERE cod_agendamento = p_cod;
END$$

CREATE PROCEDURE proc_del_agendamento(IN p_cod INT)
BEGIN
    IF NOT EXISTS (SELECT 1 FROM agendamento WHERE cod_agendamento = p_cod) THEN
        SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT = 'Agendamento nao encontrado';
    END IF;

    IF EXISTS (SELECT 1 FROM caixa WHERE cod_agendamento = p_cod) THEN
        SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT = 'Agendamento possui movimentacao de caixa associada';
    END IF;

    DELETE FROM agendamento WHERE cod_agendamento = p_cod;
END$$

-- =========================================================
-- PROCEDURES: CAIXA
-- =========================================================

-- Registra uma movimentacao e, se for de PRODUTO, ajusta o estoque na mesma transacao:
--   ENTRADA + PRODUTO = venda  -> estoque diminui (exige estoque suficiente)
--   SAIDA   + PRODUTO = compra -> estoque aumenta
--   SERVICO                    -> so movimenta o caixa
-- p_valor e o valor TOTAL da movimentacao (mantido na assinatura para compatibilidade,
-- mas o calculo oficial e feito no banco a partir do produto/servico).
CREATE PROCEDURE proc_ins_caixa(
    IN p_tipo VARCHAR(7),
    IN p_origem VARCHAR(10),
    IN p_cod_produto INT,
    IN p_id_servico INT,
    IN p_quantidade INT,
    IN p_descricao VARCHAR(120),
    IN p_valor DECIMAL(10,2),
    IN p_cod_agendamento INT
)
BEGIN
    DECLARE v_estoque INT DEFAULT NULL;
    DECLARE v_saldo DECIMAL(12,2) DEFAULT 0;
    DECLARE v_valor_unitario DECIMAL(10,2) DEFAULT NULL;
    DECLARE v_valor_total DECIMAL(10,2) DEFAULT 0;
    DECLARE v_id_servico INT DEFAULT NULL;

    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        ROLLBACK;
        RESIGNAL;
    END;

    IF p_tipo IS NULL OR p_tipo NOT IN ('ENTRADA','SAIDA') THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Tipo invalido';
    END IF;
    IF p_origem IS NULL OR p_origem NOT IN ('PRODUTO','SERVICO') THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Origem invalida';
    END IF;
    IF p_descricao IS NULL OR TRIM(p_descricao) = '' THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'A descricao e obrigatoria';
    END IF;

    START TRANSACTION;

    IF p_origem = 'PRODUTO' THEN
        IF p_id_servico IS NOT NULL OR p_cod_agendamento IS NOT NULL THEN
            SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Produto nao utiliza agendamento ou servico';
        END IF;
        IF p_quantidade IS NULL OR p_quantidade <= 0 THEN
            SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'A quantidade deve ser maior que zero';
        END IF;

        SELECT estoque,
               CASE WHEN p_tipo = 'ENTRADA' THEN valorDeVenda ELSE valorBruto END
          INTO v_estoque, v_valor_unitario
          FROM produto WHERE cod_produto = p_cod_produto FOR UPDATE;

        IF v_estoque IS NULL THEN
            SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Produto nao encontrado';
        END IF;
        IF p_tipo = 'ENTRADA' AND v_estoque < p_quantidade THEN
            SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Estoque insuficiente para a venda';
        END IF;
        SET v_valor_total = v_valor_unitario * p_quantidade;
    ELSE
        IF p_cod_agendamento IS NULL OR p_id_servico IS NULL THEN
            SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Selecione um agendamento';
        END IF;
        IF p_cod_produto IS NOT NULL OR p_quantidade IS NOT NULL THEN
            SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Servico nao utiliza produto ou quantidade';
        END IF;

        SELECT a.id_servico, s.vl_valor
          INTO v_id_servico, v_valor_total
          FROM agendamento a
          INNER JOIN servicos s ON s.id_servico = a.id_servico
         WHERE a.cod_agendamento = p_cod_agendamento
         FOR UPDATE;

        IF v_id_servico IS NULL OR v_id_servico <> p_id_servico THEN
            SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Agendamento ou servico invalido';
        END IF;
        IF EXISTS (SELECT 1 FROM caixa WHERE cod_agendamento = p_cod_agendamento) THEN
            SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Este agendamento ja foi lancado no caixa';
        END IF;
    END IF;

    IF v_valor_total IS NULL OR v_valor_total <= 0 THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'O valor cadastrado deve ser maior que zero';
    END IF;

    IF p_tipo = 'SAIDA' THEN
        SELECT COALESCE(SUM(CASE WHEN tipo = 'ENTRADA' THEN valor ELSE -valor END), 0)
          INTO v_saldo FROM caixa;
        IF v_valor_total > v_saldo THEN
            SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'A saida nao pode ser maior que o saldo disponivel';
        END IF;
    END IF;

    IF p_origem = 'PRODUTO' THEN
        UPDATE produto
           SET estoque = CASE WHEN p_tipo = 'ENTRADA' THEN estoque - p_quantidade
                              ELSE estoque + p_quantidade END
         WHERE cod_produto = p_cod_produto;
    END IF;

    INSERT INTO caixa (tipo, origem, cod_produto, id_servico, cod_agendamento, quantidade, descricao, valor)
    VALUES (p_tipo, p_origem, p_cod_produto, v_id_servico, p_cod_agendamento, p_quantidade, TRIM(p_descricao), v_valor_total);

    COMMIT;
END$$

CREATE PROCEDURE proc_selc_caixa()
BEGIN
    SELECT c.cod_mov, c.data_hora, c.tipo, c.origem,
           c.cod_produto, p.nome_prod, c.id_servico, s.nm_servico,
           c.cod_agendamento, cl.c_nome AS nome_cliente,
           c.quantidade, c.descricao, c.valor
      FROM caixa c
      LEFT JOIN produto p ON p.cod_produto = c.cod_produto
      LEFT JOIN servicos s ON s.id_servico = c.id_servico
      LEFT JOIN agendamento a ON a.cod_agendamento = c.cod_agendamento
      LEFT JOIN cliente cl ON cl.cod_cliente = a.cod_cliente
     ORDER BY c.data_hora DESC, c.cod_mov DESC;
END$$

DELIMITER ;
