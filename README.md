# oficina-mecanica-infra-banco

Banco de dados gerenciado da oficina mecânica: um Amazon RDS for PostgreSQL 18, na rede privada da VPC do cluster, provisionado por Terraform e publicado pelo GitHub Actions. Guarda o cliente, o veículo, a Ordem de Serviço, o orçamento e o estoque da aplicação.

É um dos quatro repositórios da solução (ADR-030):

| Repositório | O que contém |
|---|---|
| [`oficina-mecanica-api`](https://github.com/paulo-juchimiuk/oficina-mecanica-api) | a aplicação, os manifestos do Kubernetes, os RFCs e os ADRs |
| [`oficina-mecanica-infra-kubernetes`](https://github.com/paulo-juchimiuk/oficina-mecanica-infra-kubernetes) | a rede, o cluster EKS e o balanceador interno |
| **`oficina-mecanica-infra-banco`** | **este: o banco de dados gerenciado** |
| [`oficina-mecanica-autenticacao`](https://github.com/paulo-juchimiuk/oficina-mecanica-autenticacao) | a função de autenticação por CPF e o API Gateway |

As decisões que este repositório materializa estão no [`docs/decisoes.md`](https://github.com/paulo-juchimiuk/oficina-mecanica-api/blob/main/docs/decisoes.md) da aplicação: ADR-002 (por que PostgreSQL), ADR-031 (o banco gerenciado), ADR-030 (o contrato entre os repositórios), ADR-032 (a pipeline) e ADR-037 (branches e ambientes), com a proposta que os originou no [RFC-002](https://github.com/paulo-juchimiuk/oficina-mecanica-api/blob/main/docs/rfcs/RFC-002-banco-de-dados-gerenciado.md).

**O documento do banco**, [`docs/banco.md`](docs/banco.md), traz a justificativa da escolha do PostgreSQL gerenciado, o que o modelo relacional mudou nesta fase, como o schema garante consistência e performance nos acessos novos, e o diagrama entidade-relacionamento com a explicação de cada relacionamento.

## Tecnologias

| Tecnologia | Versão | Para quê |
|---|---|---|
| Terraform | 1.16.1 (piso 1.16 em `required_version`) | o provisionamento |
| Provider `hashicorp/aws` | 6.72.0 | o banco, a rede dele, os segredos e os parâmetros |
| Provider `hashicorp/random` | 3.9.1 | a senha do papel só de leitura |
| Amazon RDS for PostgreSQL | 18, classe `db.t4g.micro`, 20 GiB em `gp3` | o banco |
| AWS Secrets Manager e SSM Parameter Store | | as senhas e o contrato com os outros repositórios |
| Amazon S3 | | o estado do Terraform, com a trava do próprio backend |
| GitHub Actions | runner `ubuntu-24.04` | a conferência, a publicação e os botões de `apply` e `destroy` |

**Dockerfile não se aplica:** o repositório só declara infraestrutura e não tem processo próprio a empacotar.

## O que é criado

São 14 recursos, em [`infra/`](infra/):

| Arquivo | Recursos | O que é |
|---|---|---|
| `banco.tf` | grupo de sub-redes, security group, 2 regras, instância | O RDS `oficina`, com banco e usuário mestre `oficina`, nas duas sub-redes privadas da VPC, sem endereço público, com a porta 5432 aberta só para o security group dos nós |
| `segredos.tf` | senha gerada, segredo, versão do segredo | A senha do papel `autenticacao`, só de leitura, em `oficina/banco/autenticacao` |
| `contrato.tf` | 6 parâmetros do SSM | O que este repositório oferece aos outros (tabela em "O contrato") |
| `contrato-lido.tf` | | A leitura do que o repositório do cluster oferece: a VPC, as sub-redes privadas e o security group dos nós |

A senha do usuário mestre não aparece em nenhum arquivo nem no estado do Terraform: o próprio RDS a gera e a guarda no Secrets Manager, e o estado guarda só o ARN do segredo. As variáveis estão em `variables.tf`, todas com valor padrão: o nome, a classe, a versão, o tamanho do disco e `multi_az`, que liga a réplica de espera em outra zona.

## O desenho

![Diagrama de implantação do banco: a instância RDS nas sub-redes privadas da VPC, acessada pela API REST no cluster e pela função de autenticação, com os segredos e os parâmetros do contrato](docs/arquitetura/implantacao-banco.svg)

O desenho segue o diagrama de implantação do C4 Model, a mesma notação do desenho do cluster. Cada nó mostra onde a peça roda, e cada caixa diz se é criada por este repositório ou de qual outro ela vem:
- **daqui:** a instância RDS, o banco dentro dela, a senha do papel de leitura e os seis parâmetros escritos;
- **do repositório do cluster:** a rede e o cluster;
- **da aplicação:** o schema e o papel de leitura, pelas migrations.

O diagrama entidade-relacionamento está no [`docs/banco.md`](docs/banco.md).

## O contrato com os outros repositórios

**Lê**, do repositório do cluster: `/oficina/rede/vpc-id`, `/oficina/rede/sub-redes-privadas` e `/oficina/rede/sg-dos-nos`.

**Escreve**, para a aplicação e para a autenticação:

| Parâmetro | Valor |
|---|---|
| `/oficina/banco/endereco` | o endereço do banco, alcançável só de dentro da VPC |
| `/oficina/banco/porta` | `5432` |
| `/oficina/banco/nome` | `oficina` |
| `/oficina/banco/sg` | o security group do banco, onde a autenticação acrescenta a regra da função |
| `/oficina/banco/segredo-mestre-arn` | o ARN do segredo do usuário mestre, gerado pelo RDS |
| `/oficina/banco/segredo-autenticacao-arn` | o ARN do segredo do papel só de leitura |

## O schema e o papel de leitura

O schema é da aplicação: o Flyway o cria no boot dela, pelas migrations de [`src/main/resources/db/migration`](https://github.com/paulo-juchimiuk/oficina-mecanica-api/tree/main/src/main/resources/db/migration), e a carga de demonstração roda na publicação da aplicação. Este repositório entrega o banco vazio. O papel `autenticacao`, que a função de autenticação usa para consultar o cliente, também nasce de uma migration da aplicação, com `SELECT` só na tabela `cliente`; a senha dele é a que este repositório gera, e a publicação da aplicação a entrega ao Flyway.

## A ordem com os outros repositórios

O banco sobe depois do cluster, porque usa a rede dele, e antes da autenticação e da aplicação, que o leem (ADR-032):

1. [`oficina-mecanica-infra-kubernetes`](https://github.com/paulo-juchimiuk/oficina-mecanica-infra-kubernetes), `apply`;
2. **este repositório**, `apply`;
3. [`oficina-mecanica-autenticacao`](https://github.com/paulo-juchimiuk/oficina-mecanica-autenticacao), `apply`;
4. [`oficina-mecanica-api`](https://github.com/paulo-juchimiuk/oficina-mecanica-api), a publicação da aplicação.

Para derrubar, a ordem inversa: a autenticação, depois este, depois o cluster.

## Pré-requisitos

| Ferramenta | Versão | Por quê |
|---|---|---|
| Conta AWS | com permissão de administrador para quem aplica | o Terraform cria o banco, o security group, os segredos e os parâmetros |
| `aws` CLI | 2.x, testado com 2.37.9 | é a credencial do Terraform |
| Terraform | 1.16 ou superior | declarado em `required_version` |
| `kubectl` | um minor de distância do servidor 1.35, testado com 1.35.9 | para alcançar o banco por um Pod no cluster, na conferência |
| `jq` | testado com 1.8.1 | para ler a senha mestre do segredo, que é JSON, na conferência |

**O cluster precisa estar de pé**, pelo [`oficina-mecanica-infra-kubernetes`](https://github.com/paulo-juchimiuk/oficina-mecanica-infra-kubernetes), porque o banco mora na rede dele. O bucket do estado e a role da pipeline são os mesmos dos quatro repositórios, criados uma vez por conta, como o README do cluster descreve; a chave do estado deste é `banco/terraform.tfstate`.

**Custo:** cerca de US$ 0,02 por hora com o banco de pé (instância US$ 0,016, disco US$ 0,003). O ambiente é feito para subir e descer na mesma sessão de uso, e o banco é destruído com os dados.

## Como aplicar pelo terminal

```bash
cp infra/backend.hcl.example infra/backend.hcl
terraform -chdir=infra init -backend-config=backend.hcl
terraform -chdir=infra fmt -check && terraform -chdir=infra validate
terraform -chdir=infra plan -out=plano.tfplan
terraform -chdir=infra apply plano.tfplan
```

No `backend.hcl` vai o nome do bucket do estado. O `plan` mostra 14 recursos a criar. **O `apply` levou 5m21s na medição**, dos quais 5m11s esperando a AWS criar a instância, e termina imprimindo o endereço do banco e a versão do PostgreSQL em uso. O mesmo `apply` roda pela pipeline, pelo botão do workflow "Infraestrutura".

Todos os comandos deste README rodam da raiz do repositório; por isso o Terraform é chamado com `-chdir=infra`.

## Como conferir

```bash
aws rds describe-db-instances --db-instance-identifier oficina \
  --query 'DBInstances[0].[DBInstanceStatus,Engine,EngineVersion,DBInstanceClass,PubliclyAccessible,MultiAZ]'
aws secretsmanager list-secrets --query 'SecretList[].Name'
aws ssm get-parameters-by-path --path /oficina/banco/ --query 'Parameters[].Name'
```

A instância `available`, `postgres`, uma versão 18, `db.t4g.micro`, sem acesso público e sem Multi-AZ; o segredo do usuário mestre, que o RDS nomeia `rds!db-...`, e o `oficina/banco/autenticacao`; e os seis parâmetros do contrato.

**O banco só é alcançável de dentro da VPC.** Para consultá-lo à mão, um Pod descartável no cluster, com o `kubectl` apontando para ele (`aws eks update-kubeconfig --region us-east-1 --name oficina`):

```bash
ENDERECO=$(aws ssm get-parameter --name /oficina/banco/endereco --query Parameter.Value --output text)
MESTRE=$(aws ssm get-parameter --name /oficina/banco/segredo-mestre-arn --query Parameter.Value --output text)
SENHA=$(aws secretsmanager get-secret-value --secret-id "$MESTRE" --query SecretString --output text | jq -r .password)
kubectl -n oficina run psql --rm -it --restart=Never --image=postgres:18-alpine \
  --env="PGHOST=$ENDERECO" --env="PGPASSWORD=$SENHA" -- \
  psql -U oficina -d oficina -c 'select version()'
```

Com a aplicação publicada, a mesma linha mostra o schema que o Flyway criou (`-c '\dt'`), e a permissão do papel de leitura:

```bash
kubectl -n oficina run psql --rm -it --restart=Never --image=postgres:18-alpine \
  --env="PGHOST=$ENDERECO" --env="PGPASSWORD=$SENHA" -- \
  psql -U oficina -d oficina -c "select has_table_privilege('autenticacao','cliente','SELECT'), has_table_privilege('autenticacao','cliente','INSERT')"
```

devolve `t | f`: o papel lê o cliente e não escreve.

## Como destruir

Antes, a autenticação, que lê este banco.

```bash
terraform -chdir=infra plan -destroy -out=destruicao.tfplan
terraform -chdir=infra apply destruicao.tfplan
```

A destruição apaga o banco e os dados dele, sem snapshot final, de propósito: o ambiente é descartável e a primeira publicação da aplicação depois da subida o repovoa com a carga de demonstração. **Ela levou 2m01s na medição.** A mesma destruição roda pelo botão do workflow "Infraestrutura". A conferência de que nada ficou cobrando, depois de derrubar os três repositórios de infraestrutura, está no README do [`oficina-mecanica-infra-kubernetes`](https://github.com/paulo-juchimiuk/oficina-mecanica-infra-kubernetes#como-destruir).

## A pipeline

Os mesmos dois workflows do repositório do cluster, em runner hospedado pelo GitHub (`ubuntu-24.04`), entrando na AWS por OIDC, sem chave guardada (ADR-032):

- [`.github/workflows/ci.yml`](.github/workflows/ci.yml), o **"CI"**. Em todo pull request para `main` ou `homologacao`, o job **Conferência** roda `init -backend=false`, `fmt -check` e `validate`, sem credencial. Em todo push nessas duas branches, o job **Publicação** assume a role no ambiente da branch e procura a VPC `oficina`, que é o pré-requisito do banco. **Se ela existe, roda o `plan` e aplica o plano salvo**: com o cluster de pé, um merge cria o banco, se ele não existe, ou o atualiza. **Se ela não existe, escreve "Publicação pulada: o ambiente está derrubado." no resumo e termina verde.**
- [`.github/workflows/infra.yml`](.github/workflows/infra.yml), o **"Infraestrutura"**. Só pelo botão **Run workflow** da aba Actions, com a escolha entre `apply` e `destroy`.

As duas branches, `homologacao` e `main`, só recebem mudança por pull request, e publicam nos ambientes do GitHub `homologacao` e `producao`, que apontam para o mesmo banco na AWS (ADR-037). Os workflows leem dois segredos do repositório: `AWS_ROLE_ARN` e `TF_STATE_BUCKET`.

**Deploy ativo:** o banco é efêmero, criado e destruído a cada sessão de uso, e só é alcançável de dentro da VPC. A evidência de cada publicação é a execução dela na aba **Actions** deste repositório. Um merge com o ambiente derrubado termina verde com a publicação pulada, então a execução mais recente pode não ser uma publicação. A última que publicou, com o cluster de pé, é a [CI #6](https://github.com/paulo-juchimiuk/oficina-mecanica-infra-banco/actions/runs/49587339510), de 15/12/2026.

## As decisões deste repositório

**Sub-redes privadas, sem NAT.** O banco recebe conexões e não inicia nenhuma, então as sub-redes dele não têm rota para fora da VPC. Sem endereço público e sem rota, ele só é alcançável de dentro da VPC, e dentro dela só pelo security group dos nós e, quando a autenticação sobe, pelo da função (ADR-031).

**A regra de entrada é um recurso próprio.** O security group do banco não declara regras embutidas, porque o repositório da autenticação acrescenta a dele no mesmo security group; com regra embutida, cada `apply` deste repositório apagaria a regra do outro. A saída é declarada, porque o Terraform remove a regra de saída padrão do security group.

**Uma zona, com o Multi-AZ a uma variável.** A réplica de espera em outra zona dobraria o custo por hora e o tempo de subida de um ambiente que não fica de pé. Num ambiente permanente, `multi_az = true` no `terraform.tfvars` a liga.

**Configuração de ambiente descartável:** sem cópia de segurança automática, sem snapshot final, sem proteção contra exclusão, e com as mudanças aplicadas na hora, e não na janela de manutenção. Num ambiente permanente, essas são as primeiras quatro linhas a mudar em `banco.tf`.

**A conexão é cifrada.** O RDS exige TLS por padrão a partir do PostgreSQL 15, e o driver JDBC da aplicação e o `psql` negociam TLS sozinhos quando o servidor o exige.

**O segredo do papel de leitura tem nome fixo e janela de recuperação zero.** Um segredo apagado com a janela padrão fica 30 dias agendado para exclusão, e o `apply` seguinte falharia ao criar outro com o mesmo nome.

## As APIs

Este repositório não expõe API. As da aplicação estão documentadas no contrato OpenAPI, [`openapi.yaml`](https://github.com/paulo-juchimiuk/oficina-mecanica-api/blob/main/openapi.yaml), servido pelo Swagger da própria aplicação em `http://localhost:8080/swagger-ui.html` na execução local, e a forma de chamá-las está no README do [`oficina-mecanica-api`](https://github.com/paulo-juchimiuk/oficina-mecanica-api). A collection do Postman, [`oficina-demo.postman_collection.json`](https://github.com/paulo-juchimiuk/oficina-mecanica-api/blob/main/docs/oficina-demo.postman_collection.json), percorre a solução pelo API Gateway, da autenticação do cliente pelo CPF até uma Ordem de Serviço entregue.
