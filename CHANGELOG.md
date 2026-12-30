# Changelog

## [0.6.2](https://github.com/gcc188-cooperativa/gcc188-infra/compare/v0.6.1...v0.6.2) (2026-12-30)


### Bug Fixes

* **backup:** atualizar resticprofile para 0.35.0 e validar dump ([#78](https://github.com/gcc188-cooperativa/gcc188-infra/issues/78)) ([b69b289](https://github.com/gcc188-cooperativa/gcc188-infra/commit/b69b2895e36e11b291e8b85388d3b80176442d6a))

## [0.6.1](https://github.com/gcc188-cooperativa/gcc188-infra/compare/v0.6.0...v0.6.1) (2026-12-27)


### Bug Fixes

* **e2e:** enviar período na consulta de inadimplência (RF-REL-03) ([#74](https://github.com/gcc188-cooperativa/gcc188-infra/issues/74)) ([ba7e932](https://github.com/gcc188-cooperativa/gcc188-infra/commit/ba7e932a3b5b64ddd5de12b4fe95dbd8d9133d08))
* **scripts:** validar GHCR_OWNER e orientar falha de pull (RNF-15) ([#72](https://github.com/gcc188-cooperativa/gcc188-infra/issues/72)) ([fb5be9f](https://github.com/gcc188-cooperativa/gcc188-infra/commit/fb5be9fac3031629567cda1220795dd61e9a1980))

## [0.6.0](https://github.com/gcc188-cooperativa/gcc188-infra/compare/v0.5.2...v0.6.0) (2026-12-24)


### Features

* **backup:** migrar para restic, resticprofile e supercronic ([#64](https://github.com/gcc188-cooperativa/gcc188-infra/issues/64)) ([fde406a](https://github.com/gcc188-cooperativa/gcc188-infra/commit/fde406a31db39e74f91eaa587a9b200a453ae1dc))

## [0.5.2](https://github.com/gcc188-cooperativa/gcc188-infra/compare/v0.5.1...v0.5.2) (2026-12-24)


### Bug Fixes

* **e2e:** eliminar credenciais fixas e alinhar versões ([#62](https://github.com/gcc188-cooperativa/gcc188-infra/issues/62)) ([babe94d](https://github.com/gcc188-cooperativa/gcc188-infra/commit/babe94d0f5c84e9ff10af30444bd947d5cc5619c))

## [0.5.1](https://github.com/gcc188-cooperativa/gcc188-infra/compare/v0.5.0...v0.5.1) (2026-12-23)


### Bug Fixes

* **scripts:** remover credencial local fixa e exceção de senha ([#58](https://github.com/gcc188-cooperativa/gcc188-infra/issues/58)) ([ba6b15b](https://github.com/gcc188-cooperativa/gcc188-infra/commit/ba6b15bae771fac18ab8f24015f943d632f5750b))

## [0.5.0](https://github.com/gcc188-cooperativa/gcc188-infra/compare/v0.4.2...v0.5.0) (2026-12-19)


### Features

* **scripts:** incorporar Podman, modo --source e subida sem token ([#48](https://github.com/gcc188-cooperativa/gcc188-infra/issues/48)) ([7454d3a](https://github.com/gcc188-cooperativa/gcc188-infra/commit/7454d3aae532e3dbd5ff6ab38f4a9aad7364c60b))

## [0.4.2](https://github.com/gcc188-cooperativa/gcc188-infra/compare/v0.4.1...v0.4.2) (2026-12-18)


### Bug Fixes

* **versoes:** tornar gate de imagens estrito e agendar e2e-edge ([#42](https://github.com/gcc188-cooperativa/gcc188-infra/issues/42)) ([a7f34aa](https://github.com/gcc188-cooperativa/gcc188-infra/commit/a7f34aa7ec4b57d05e0587f36d830e82951dbe70))

## [0.4.1](https://github.com/gcc188-cooperativa/gcc188-infra/compare/v0.4.0...v0.4.1) (2026-12-14)


### Bug Fixes

* **release:** anotar VERSION para o Release Please ([#38](https://github.com/gcc188-cooperativa/gcc188-infra/issues/38)) ([3006130](https://github.com/gcc188-cooperativa/gcc188-infra/commit/3006130427772b6e2503a8383045ccf6dd0abe7e))

## [0.4.0](https://github.com/gcc188-cooperativa/gcc188-infra/compare/v0.3.0...v0.4.0) (2026-12-14)


### Features

* **backup:** backup agendado, restauração e cópia externa ([04d7cad](https://github.com/gcc188-cooperativa/gcc188-infra/commit/04d7cada0b390489f6a021ac23d681bd9906132a))
* banco de desenvolvimento, DataGrip e correções do e2e ([#29](https://github.com/gcc188-cooperativa/gcc188-infra/issues/29)) ([ccbe409](https://github.com/gcc188-cooperativa/gcc188-infra/commit/ccbe40912e99b43df655e43d1e64ffe0a7e16efe))
* **compose:** perfis de desenvolvimento e produção ([210fbe4](https://github.com/gcc188-cooperativa/gcc188-infra/commit/210fbe4a0341a26b1c7718faf34e6e7bf76f994a))
* **compose:** serviços base do Compose (redes edge/internal e perfis) ([5088867](https://github.com/gcc188-cooperativa/gcc188-infra/commit/508886707906119c584c7a9c91a142e49e71342b))
* **observabilidade:** perfil opcional Loki + Alloy + Grafana ([1639b33](https://github.com/gcc188-cooperativa/gcc188-infra/commit/1639b33174326ad649e5a69f7c953cf781ee6269))
* **scripts:** ciclo de vida do ambiente ([69679fe](https://github.com/gcc188-cooperativa/gcc188-infra/commit/69679fe8ce1d21c5d85491862f2d5f3132fd5ec7))


### Bug Fixes

* **ci:** bump da action do Trivy para v0.36.0 ([#10](https://github.com/gcc188-cooperativa/gcc188-infra/issues/10)) ([2ec500f](https://github.com/gcc188-cooperativa/gcc188-infra/commit/2ec500f5121f84d25aa7393c46a2ff418cb7f5d6))
* **scripts:** integra infraestrutura da Sprint 2 ([#26](https://github.com/gcc188-cooperativa/gcc188-infra/issues/26)) ([2109fbf](https://github.com/gcc188-cooperativa/gcc188-infra/commit/2109fbf4c7dae7933f77e0efba57291518bd57c2))

## [0.3.0](https://github.com/gcc188-cooperativa/gcc188-infra/compare/gcc188-infra-v0.2.0...gcc188-infra-v0.3.0) (2026-12-03)


### Features

* banco de desenvolvimento, DataGrip e correções do e2e ([#29](https://github.com/gcc188-cooperativa/gcc188-infra/issues/29)) ([ccbe409](https://github.com/gcc188-cooperativa/gcc188-infra/commit/ccbe40912e99b43df655e43d1e64ffe0a7e16efe))

## [0.2.0](https://github.com/gcc188-cooperativa/gcc188-infra/compare/gcc188-infra-v0.1.0...gcc188-infra-v0.2.0) (2026-11-25)


### Features

* **backup:** backup agendado, restauração e cópia externa ([04d7cad](https://github.com/gcc188-cooperativa/gcc188-infra/commit/04d7cada0b390489f6a021ac23d681bd9906132a))
* **compose:** perfis de desenvolvimento e produção ([210fbe4](https://github.com/gcc188-cooperativa/gcc188-infra/commit/210fbe4a0341a26b1c7718faf34e6e7bf76f994a))
* **compose:** serviços base do Compose (redes edge/internal e perfis) ([5088867](https://github.com/gcc188-cooperativa/gcc188-infra/commit/508886707906119c584c7a9c91a142e49e71342b))
* **observabilidade:** perfil opcional Loki + Alloy + Grafana ([1639b33](https://github.com/gcc188-cooperativa/gcc188-infra/commit/1639b33174326ad649e5a69f7c953cf781ee6269))
* **scripts:** ciclo de vida do ambiente ([69679fe](https://github.com/gcc188-cooperativa/gcc188-infra/commit/69679fe8ce1d21c5d85491862f2d5f3132fd5ec7))


### Bug Fixes

* **ci:** bump da action do Trivy para v0.36.0 ([#10](https://github.com/gcc188-cooperativa/gcc188-infra/issues/10)) ([2ec500f](https://github.com/gcc188-cooperativa/gcc188-infra/commit/2ec500f5121f84d25aa7393c46a2ff418cb7f5d6))
* **scripts:** integra infraestrutura da Sprint 2 ([#26](https://github.com/gcc188-cooperativa/gcc188-infra/issues/26)) ([2109fbf](https://github.com/gcc188-cooperativa/gcc188-infra/commit/2109fbf4c7dae7933f77e0efba57291518bd57c2))
