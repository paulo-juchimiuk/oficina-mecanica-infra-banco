# O banco de dados da oficina

Este documento cobre quatro pontos sobre o banco da oficina mecânica:

- por que ele é PostgreSQL e por que é gerenciado;
- o que o modelo relacional precisou mudar nesta fase, e o que não mudou;
- como o schema garante consistência e performance nos acessos novos;
- o diagrama entidade-relacionamento, com a explicação de cada relacionamento.

O schema é da aplicação: nasce das migrations do Flyway em [`oficina-mecanica-api/src/main/resources/db/migration`](https://github.com/paulo-juchimiuk/oficina-mecanica-api/tree/main/src/main/resources/db/migration), e este repositório provisiona o banco que as recebe.

## A escolha: PostgreSQL, gerenciado pelo Amazon RDS

**Relacional, porque o domínio é relacional e transacional** (ADR-002):
- **Referências por identidade.** A Ordem de Serviço referencia cliente, veículo, serviços e peças por identidade.
- **Invariantes entre linhas.** As que mais importam são o saldo de estoque nunca negativo e a reserva nunca maior que o saldo, e o PostgreSQL as guarda no próprio banco, com `CHECK` e chave estrangeira.
- **Trava pessimista de linha.** É ela que serializa duas operações simultâneas sobre a mesma peça ou a mesma OS (ADR-019 e ADR-020).
- **O instante de cada transição.** O banco guarda quando cada mudança de status aconteceu, e é daí que sai o tempo médio de execução (ADR-008).

**A alternativa recusada foi um banco de documentos.** Ele resolveria bem a leitura de uma OS inteira, mas pioraria justamente o núcleo, que é consistência entre agregados sob concorrência.

**Gerenciado, porque operar banco não é o negócio da oficina** ([RFC-002](https://github.com/paulo-juchimiuk/oficina-mecanica-api/blob/main/docs/rfcs/RFC-002-banco-de-dados-gerenciado.md) e ADR-031). Cópia de segurança, atualização de versão e troca para outra zona quando uma cai são, num serviço gerenciado, opções de configuração, e não um sistema a mais para manter. E o banco sai dos nós do cluster, que passam a rodar só a aplicação.

A instância tem esta configuração:

| Item | Valor | Por quê |
|---|---|---|
| Motor e versão | Amazon RDS for PostgreSQL 18 | a major corrente (ADR-016), a mesma do `postgres:18-alpine` da execução local |
| Classe | `db.t4g.micro`, 20 GiB em `gp3` | a menor classe que roda o PostgreSQL 18, suficiente para a carga de uma oficina de médio porte |
| Zonas | uma, com `multi_az` a uma variável | a réplica de espera dobraria o custo e o tempo de subida de um ambiente criado e destruído a cada uso |
| Rede | sub-redes privadas, sem endereço público e sem rota para fora | o banco recebe conexões e não inicia nenhuma |
| Acesso | porta 5432 só para os nós do cluster e para a função de autenticação | por security group, com uma regra para cada um |
| Senha mestre | gerada e guardada pelo próprio RDS no Secrets Manager | ela nunca passa pelo Terraform |
| Conexão | cifrada por TLS | o RDS exige TLS por padrão a partir do PostgreSQL 15 |

As decisões estão em [`docs/decisoes.md`](https://github.com/paulo-juchimiuk/oficina-mecanica-api/blob/main/docs/decisoes.md) da aplicação.

## O que mudou nesta fase

| Mudança | Onde | Por quê |
|---|---|---|
| **O banco passa a ser gerenciado**, um RDS nas sub-redes privadas da VPC do cluster | [`infra/banco.tf`](../infra/banco.tf) | o enunciado pede banco gerenciado (ADR-031) |
| **Nasce o papel `autenticacao`**, com `LOGIN` e `SELECT` só na tabela `cliente` | migration [`V00.03.00_001__PAPEL_DE_LEITURA_DA_AUTENTICACAO.sql`](https://github.com/paulo-juchimiuk/oficina-mecanica-api/blob/main/src/main/resources/db/migration/V00.03.00_001__PAPEL_DE_LEITURA_DA_AUTENTICACAO.sql) da aplicação; a senha é gerada por este repositório, em [`infra/segredos.tf`](../infra/segredos.tf) | a função de autenticação consulta o cliente, e com este papel ela só consegue ler essa tabela |

**Nenhuma tabela, coluna, restrição ou índice mudou.** O schema continua sendo o da primeira migration, [`V00.01.00_001__SCHEMA_INICIAL.sql`](https://github.com/paulo-juchimiuk/oficina-mecanica-api/blob/main/src/main/resources/db/migration/V00.01.00_001__SCHEMA_INICIAL.sql). Ela tem:
- 12 tabelas;
- 15 índices criados por `CREATE INDEX`, nas chaves estrangeiras e no status da OS;
- 32 índices no total nas 12 tabelas, contando os das 12 chaves primárias e das 5 restrições de unicidade.

O motivo é que cada acesso novo da fase já é atendido por uma restrição ou um índice que existia, como a seção seguinte mostra. Um índice sem consulta para servir só custaria escrita.

O banco de pé tem uma 13ª tabela, a `flyway_schema_history`, que o Flyway cria para registrar as migrations aplicadas. Ela não é do domínio, não está no diagrama e tem os próprios 2 índices, então o `pg_indexes` do banco de pé mostra 34.

## Consistência e performance

Os acessos que esta fase criou, cada um com o que o atende:

| Acesso novo | A consulta | O que atende |
|---|---|---|
| **A função de autenticação procura o cliente pelo CPF**, e lê se ele está ativo | `select ativo from cliente where documento = ?` | **Performance:** a restrição `UNIQUE` de `cliente.documento` cria o índice que a consulta usa, e garante no máximo uma linha. **Consistência:** a restrição `documento_apenas_digitos` garante o formato, 11 ou 14 dígitos, e o papel `autenticacao` não escreve em nada |
| **A aplicação confere que a OS é do cliente** do token, nas três rotas de acompanhamento | a OS pelo `codigo_acompanhamento`, depois o documento do cliente dela pela chave primária | **Performance:** a restrição `UNIQUE` de `ordem_servico.codigo_acompanhamento` e a chave primária de `cliente`. **Consistência:** a aprovação e a recusa do orçamento leem a OS com `SELECT ... FOR UPDATE`, e duas respostas simultâneas são serializadas (ADR-020) |
| **O dashboard mostra o volume diário de OS e o tempo médio por status** | nenhuma no banco | **Performance:** o volume sai das transações de abertura que o agente do New Relic registra, e o tempo médio sai do evento `TransicaoDeStatus`, que a aplicação envia a cada mudança de status (ADR-038). O dashboard não consulta o banco, então não pede índice. **Consistência:** o evento sai depois do commit, e uma transição desfeita não vira dado no dashboard |

O mesmo instante de cada transição fica em `transicao_status`, e o índice `idx_transicao_os_data`, em `(ordem_servico_id, data_hora)`, atende o tempo médio de execução que a própria API calcula (ADR-008).

As garantias de consistência que já estavam no schema continuam no banco, e não só na aplicação:
- toda chave estrangeira é `NOT NULL`;
- o saldo de estoque nunca fica negativo, e a reserva nunca passa do saldo (`saldo_nunca_negativo`, `reserva_dentro_do_saldo`);
- o status da OS e das transições só aceita os sete valores da máquina de estados;
- a versão do orçamento é única dentro da OS (`versao_unica_por_os`);
- valores em dinheiro nunca são negativos e só aceitam `BRL`.

## O diagrama entidade-relacionamento

![Diagrama entidade-relacionamento das 12 tabelas, em notação pé de galinha](arquitetura/er.svg)

O desenho usa a notação pé de galinha (crow's foot), uma notação publicada e de uso corrente em modelagem relacional:
- as duas barras marcam o lado "exatamente um";
- o círculo com o pé marca o lado "zero ou muitos".

`PK` marca a chave primária, `FK` a chave estrangeira e `UK` a coluna com restrição de unicidade. Cada tabela mostra as chaves e uma seleção das colunas; a lista completa está na migration.

## Os relacionamentos

São 15, um para cada chave estrangeira do schema. Todos são de um para muitos, e em todos o lado "um" é obrigatório, porque toda chave estrangeira é `NOT NULL`. A tabela `usuario` guarda o login dos funcionários, do contexto de autenticação (ADR-009), e nenhuma outra tabela aponta para ela.

**Cadastro**

| Relacionamento | Chave | O que significa |
|---|---|---|
| `cliente` 1 para N `veiculo` | `veiculo.cliente_id` | Todo veículo tem um dono, e um cliente pode ter vários veículos ou nenhum. O veículo é agregado próprio, com a placa como atributo único e alterável (ADR-006) |

**Ordem de Serviço**

| Relacionamento | Chave | O que significa |
|---|---|---|
| `cliente` 1 para N `ordem_servico` | `ordem_servico.cliente_id` | A OS é aberta para um cliente, que pode ter várias ao longo do tempo |
| `veiculo` 1 para N `ordem_servico` | `ordem_servico.veiculo_id` | A OS é do atendimento de um veículo, que pode voltar à oficina. O banco não amarra o veículo ao mesmo cliente da OS: quem garante é o caso de uso de abertura, que responde 409 com o veículo de outro cliente |
| `ordem_servico` 1 para N `transicao_status` | `transicao_status.ordem_servico_id` | Cada mudança de status grava uma linha, com o status de origem, o de destino e o instante. A abertura grava a primeira, com origem nula. É daí que sai o tempo médio de execução (ADR-008) |
| `ordem_servico` 1 para N `orcamento` | `orcamento.ordem_servico_id` | O orçamento é versionado dentro da OS: a versão 1 nasce com o primeiro item, e um reparo adicional abre outra. Cada versão fica imutável depois de enviada e carrega a própria aprovação ou reprovação (ADR-006). A restrição `versao_unica_por_os` impede duas versões com o mesmo número |
| `ordem_servico` 1 para N `item_servico` | `item_servico.ordem_servico_id` | Os serviços lançados na OS |
| `orcamento` 1 para N `item_servico` | `item_servico.orcamento_origem_id` | A versão do orçamento que introduziu o item. É ela que separa o escopo aprovado do reparo adicional recusado (ADR-006) |
| `servico` 1 para N `item_servico` | `item_servico.servico_id` | O serviço do catálogo. O valor da mão de obra é copiado para o item no lançamento (`valor_mao_de_obra_snapshot`), e uma mudança de preço no catálogo não altera orçamento já feito |
| `ordem_servico` 1 para N `item_peca` | `item_peca.ordem_servico_id` | As peças lançadas na OS, com a quantidade |
| `orcamento` 1 para N `item_peca` | `item_peca.orcamento_origem_id` | A versão do orçamento que introduziu o item, pela mesma regra do item de serviço |
| `peca` 1 para N `item_peca` | `item_peca.peca_id` | A peça do estoque, com o preço copiado no lançamento (`preco_snapshot`) |

**Estoque**

| Relacionamento | Chave | O que significa |
|---|---|---|
| `ordem_servico` 1 para N `reserva_peca` | `reserva_peca.ordem_servico_id` | Na aprovação do orçamento, a peça é separada para a OS. A reserva tem ciclo próprio, ativa, consumida ou devolvida: ela é consumida quando o mecânico retira a peça, que é quando sai do saldo (ADR-013) |
| `peca` 1 para N `reserva_peca` | `reserva_peca.peca_id` | A peça reservada. A mesma peça pode ter duas reservas na mesma OS, em situações diferentes, e por isso a retirada e a devolução identificam a reserva, e não a peça (ADR-013) |
| `ordem_servico` 1 para N `pendencia_peca` | `pendencia_peca.ordem_servico_id` | Com estoque insuficiente, a reserva separa o que existe e abre uma pendência do que faltou, na mesma operação, e a OS segue em execução (ADR-013) |
| `peca` 1 para N `pendencia_peca` | `pendencia_peca.peca_id` | A peça que faltou, com a quantidade e o instante em que a falta foi detectada. É o insumo da decisão de compra |
