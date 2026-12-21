# Boutique e-commerce - Groupe 3
Application Flask + MySQL (gestion d'une boutique en ligne).

## Lancer en local
1. Créer la base (voir `sql/01_creation_tables.sql` puis `sql/02_donnees_test.sql`).
2. `python -m venv venv`, puis activer : `venv\Scripts\activate` (Windows).
3. `pip install -r requirements.txt`
4. Copier `.env.example` en `.env` et remplir les valeurs (DB_PASSWORD = mot de passe MySQL).
5. `python app.py` puis ouvrir http://127.0.0.1:5000

## Comptes de test (mot de passe : Passer123)
admin@boutique.test, gestion@boutique.test, livreur1@boutique.test, awa@boutique.test

## Déploiement (Render)
Build : `pip install -r requirements.txt` - Start : `gunicorn app:app`
Variables : DB_HOST, DB_PORT, DB_NAME, DB_USER, DB_PASSWORD, SECRET_KEY.
