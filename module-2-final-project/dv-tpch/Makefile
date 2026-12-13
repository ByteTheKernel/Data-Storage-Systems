TR = docker compose exec -T trino trino --output-format ALIGNED

up:           ## поднять Trino и PostgreSQL
	docker compose up -d

wait:         ## дождаться готовности Trino
	@until $(TR) --execute "SELECT 1" >/dev/null 2>&1; do echo "ждём Trino..."; sleep 5; done

all: up wait  ## DDL + копия tpch.tiny + полная загрузка + проверки
	./scripts/run_all.sh

daily:        ## загрузка за день: make daily DAY=1992-01-02
	./scripts/run_daily.sh $(DAY)

checks:       ## проверки качества
	$(TR) < sql/05_checks.sql

constraints:  ## необязательно: PK/FK в PostgreSQL
	docker compose exec -T postgres psql -U postgres -d tpch -v ON_ERROR_STOP=1 < sql/06_postgres_constraints.sql

shell:        ## интерактивный клиент Trino
	docker compose exec trino trino

psql:         ## интерактивный psql
	docker compose exec postgres psql -U postgres -d tpch

stop:         ## остановить контейнеры, данные сохраняются
	docker compose stop

down:         ## удалить контейнеры (данные PostgreSQL пропадут)
	docker compose down
