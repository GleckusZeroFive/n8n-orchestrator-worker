# Contributing to n8n Orchestrator + Worker

## Development Setup

1. Clone the repo:

```bash
git clone https://github.com/GleckusZeroFive/n8n-orchestrator-worker.git
cd n8n-orchestrator-worker
```

2. Configure:

```bash
cp .env.example .env
# Set database and n8n credentials
```

3. Set up the database:

```bash
# Run SQL scripts from sql/ against your PostgreSQL (Supabase or local)
psql -f sql/01_schema.sql
psql -f sql/02_seed_data.sql
```

4. Import workflows into n8n from `workflows/`.

## Project Structure

- `workflows/` — n8n workflow JSON files (orchestrator + workers)
- `sql/` — PostgreSQL schema and seed data
- `docs/` — architecture docs and test cases
- `.env.example` — environment variables template

## How to Contribute

1. Fork the repository
2. Create a feature branch: `git checkout -b feature/your-feature`
3. Make your changes
4. Test the workflow in n8n
5. Export the updated workflow JSON
6. Commit with a clear message
7. Push and open a Pull Request

## Key Areas for Contribution

- **New workers** — adding specialized worker workflows
- **Error handling** — improving the 3-level error handling system
- **SQL schema** — optimizing session state storage
- **Documentation** — expanding test cases and architecture docs

## Workflow Editing

- Edit workflows in the n8n UI
- Export as JSON and commit to `workflows/`
- Keep orchestrator and worker workflows separate
- Document any new environment variables in `.env.example`

## Reporting Issues

Open an issue with:
- Workflow execution logs
- Input data that triggered the issue
- Expected vs actual behavior
