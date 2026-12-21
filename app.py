"""Boutique e-commerce - Groupe 3. Application Flask + MySQL (PyMySQL)."""
import os
from decimal import Decimal
from functools import wraps

import pymysql
from dotenv import load_dotenv
from flask import (Flask, abort, flash, g, redirect, render_template, request,
                   session, url_for)
from pymysql.cursors import DictCursor
from werkzeug.security import check_password_hash, generate_password_hash

load_dotenv()
app = Flask(__name__)
app.secret_key = os.environ.get("SECRET_KEY", "dev-only")


# ---------- Base de donnees ----------
def db():
    if "db" not in g:
        g.db = pymysql.connect(
            host=os.environ.get("DB_HOST", "127.0.0.1"),
            port=int(os.environ.get("DB_PORT", 3306)),
            user=os.environ.get("DB_USER", "root"),
            password=os.environ.get("DB_PASSWORD", ""),
            database=os.environ.get("DB_NAME", "boutique"),
            charset="utf8mb4", cursorclass=DictCursor, autocommit=False)
    return g.db


@app.teardown_appcontext
def close_db(_):
    conn = g.pop("db", None)
    if conn:
        conn.close()


def q(sql, args=(), one=False):
    """SELECT : renvoie une liste de dictionnaires (ou un seul)."""
    with db().cursor() as cur:
        cur.execute(sql, args)
        rows = cur.fetchall()
    db().commit()
    return (rows[0] if rows else None) if one else rows


def run(sql, args=()):
    """INSERT/UPDATE/DELETE dans la transaction courante."""
    with db().cursor() as cur:
        cur.execute(sql, args)
        return cur


# ---------- Droits ----------
def role_required(*roles):
    def deco(f):
        @wraps(f)
        def wrapper(*a, **kw):
            if "uid" not in session:
                return redirect(url_for("login"))
            if session["role"] not in roles:
                abort(403)
            return f(*a, **kw)
        return wrapper
    return deco


def client_id():
    r = q("SELECT id_client FROM client WHERE id_utilisateur=%s", (session["uid"],), one=True)
    return r["id_client"] if r else None


HOME = {"client": "catalogue", "gestionnaire": "gest_commandes",
        "livreur": "livreur_livraisons", "administrateur": "admin_comptes"}


@app.context_processor
def inject():
    return {"cart_count": sum(session.get("cart", {}).values())}


@app.errorhandler(403)
def forbidden(_):
    return render_template("message.html", titre="Accès refusé",
                           texte="Votre rôle ne permet pas cette action."), 403


# ---------- Comptes ----------
@app.route("/")
def index():
    if "uid" in session:
        return redirect(url_for(HOME[session["role"]]))
    return redirect(url_for("catalogue"))


@app.route("/inscription", methods=["GET", "POST"])
def inscription():
    if request.method == "POST":
        f = request.form
        if len(f["password"]) < 6:
            flash("Mot de passe trop court (6 caractères minimum).", "danger")
        elif q("SELECT 1 FROM utilisateur WHERE email=%s", (f["email"].strip().lower(),), one=True):
            flash("Cette adresse e-mail est déjà utilisée.", "danger")
        else:
            try:
                uid = run("INSERT INTO utilisateur (email, mot_de_passe_hash, role) VALUES (%s,%s,'client')",
                          (f["email"].strip().lower(), generate_password_hash(f["password"]))).lastrowid
                run("INSERT INTO client (nom, prenom, telephone, id_utilisateur) VALUES (%s,%s,%s,%s)",
                    (f["nom"], f["prenom"], f["telephone"], uid))
                db().commit()
                flash("Compte créé. Connectez-vous.", "success")
                return redirect(url_for("login"))
            except pymysql.MySQLError:
                db().rollback()
                flash("Données invalides.", "danger")
    return render_template("inscription.html")


@app.route("/connexion", methods=["GET", "POST"])
def login():
    if request.method == "POST":
        u = q("SELECT * FROM utilisateur WHERE email=%s", (request.form["email"].strip().lower(),), one=True)
        if u and check_password_hash(u["mot_de_passe_hash"], request.form["password"]):
            session.clear()
            session.update(uid=u["id_utilisateur"], role=u["role"], email=u["email"])
            return redirect(url_for(HOME[u["role"]]))
        flash("E-mail ou mot de passe incorrect.", "danger")
    return render_template("connexion.html")


@app.route("/deconnexion")
def logout():
    session.clear()
    return redirect(url_for("catalogue"))


# ---------- Client : catalogue, panier, commande ----------
@app.route("/catalogue")
def catalogue():
    cat = request.args.get("cat", type=int)
    mot = request.args.get("q", "").strip()
    sql, args = "SELECT * FROM produit WHERE actif=TRUE", []
    if cat:
        sql += " AND id_categorie=%s"; args.append(cat)
    if mot:
        sql += " AND designation LIKE %s"; args.append(f"%{mot}%")
    return render_template("catalogue.html", produits=q(sql + " ORDER BY designation", args),
                           categories=q("SELECT * FROM categorie ORDER BY libelle"), cat=cat, mot=mot)


@app.route("/panier/ajouter/<int:pid>", methods=["POST"])
def panier_ajouter(pid):
    p = q("SELECT stock_actuel FROM produit WHERE id_produit=%s AND actif=TRUE", (pid,), one=True)
    if not p:
        abort(404)
    cart = session.get("cart", {})
    qte = max(1, request.form.get("quantite", 1, type=int))
    cart[str(pid)] = min(cart.get(str(pid), 0) + qte, max(p["stock_actuel"], 1))
    session["cart"] = cart
    flash("Produit ajouté au panier.", "success")
    return redirect(request.referrer or url_for("catalogue"))


def lignes_panier():
    cart, lignes = session.get("cart", {}), []
    for pid, qte in cart.items():
        p = q("SELECT * FROM produit WHERE id_produit=%s AND actif=TRUE", (int(pid),), one=True)
        if p:
            lignes.append({**p, "quantite": qte, "sous_total": p["prix_vente"] * qte})
    return lignes


@app.route("/panier", methods=["GET", "POST"])
def panier():
    if request.method == "POST":  # mise a jour / suppression
        cart = {}
        for pid in session.get("cart", {}):
            n = request.form.get(f"q{pid}", 0, type=int)
            if n > 0:
                cart[pid] = n
        session["cart"] = cart
        return redirect(url_for("panier"))
    lignes = lignes_panier()
    return render_template("panier.html", lignes=lignes, total=sum(l["sous_total"] for l in lignes))


@app.route("/commander", methods=["GET", "POST"])
@role_required("client")
def commander():
    lignes = lignes_panier()
    if not lignes:
        flash("Votre panier est vide.", "warning")
        return redirect(url_for("catalogue"))
    cid = client_id()
    adresses = q("SELECT * FROM adresse WHERE id_client=%s", (cid,))
    modes = q("SELECT * FROM mode_paiement ORDER BY id_mode")
    if request.method == "POST":
        f = request.form
        conn = db()
        try:
            if f.get("adresse") == "nouvelle":
                if not f.get("quartier") or not f.get("ville"):
                    raise ValueError("Quartier et ville obligatoires.")
                ida = run("INSERT INTO adresse (id_client, rue, quartier, ville, repere) VALUES (%s,%s,%s,%s,%s)",
                          (cid, f.get("rue") or None, f["quartier"], f["ville"], f.get("repere") or None)).lastrowid
            else:
                ida = int(f["adresse"])
                if not q("SELECT 1 FROM adresse WHERE id_adresse=%s AND id_client=%s", (ida, cid), one=True):
                    raise ValueError("Adresse invalide.")
            mode = q("SELECT * FROM mode_paiement WHERE id_mode=%s", (int(f["mode"]),), one=True)
            if not mode:
                raise ValueError("Mode de paiement invalide.")
            # --- transaction unique : tout ou rien ---
            total, manquants = Decimal(0), []
            cmd = run("INSERT INTO commande (id_adresse, statut) VALUES (%s,'confirmée')", (ida,)).lastrowid
            for l in sorted(lignes, key=lambda x: x["id_produit"]):
                with conn.cursor() as cur:  # verrou : evite la vente simultanee du meme stock
                    cur.execute("SELECT prix_vente, stock_actuel, designation FROM produit "
                                "WHERE id_produit=%s AND actif=TRUE FOR UPDATE", (l["id_produit"],))
                    p = cur.fetchone()
                if not p or p["stock_actuel"] < l["quantite"]:
                    manquants.append(l["designation"]); continue
                run("INSERT INTO ligne_commande VALUES (%s,%s,%s,%s)", (cmd, l["id_produit"], l["quantite"], p["prix_vente"]))
                run("UPDATE produit SET stock_actuel=stock_actuel-%s WHERE id_produit=%s", (l["quantite"], l["id_produit"]))
                run("INSERT INTO mouvement_stock (id_produit,type,quantite) VALUES (%s,'vente',%s)", (l["id_produit"], -l["quantite"]))
                total += p["prix_vente"] * l["quantite"]
            if manquants:
                conn.rollback()
                flash("Stock insuffisant pour : " + ", ".join(manquants) + ". Le gestionnaire est informé.", "danger")
                return redirect(url_for("panier"))
            en_ligne = mode["libelle"] != "Paiement à la livraison"
            run("INSERT INTO paiement (id_commande,id_mode,montant,reference_transaction,statut,date_paiement) "
                "VALUES (%s,%s,%s,%s,%s,%s)",
                (cmd, mode["id_mode"], total, f"SIM-{cmd:06d}" if en_ligne else None,
                 "réussi" if en_ligne else "en attente", __import__("datetime").datetime.now() if en_ligne else None))
            conn.commit()
            session["cart"] = {}
            flash(f"Commande n°{cmd} enregistrée (paiement simulé).", "success")
            return redirect(url_for("mes_commandes"))
        except (ValueError, KeyError, pymysql.MySQLError) as e:
            conn.rollback()
            flash(str(e) if isinstance(e, ValueError) else "Erreur lors de l'enregistrement.", "danger")
    return render_template("commander.html", lignes=lignes, total=sum(l["sous_total"] for l in lignes),
                           adresses=adresses, modes=modes)


COMMANDES_SQL = """
SELECT c.id_commande, c.date_commande, c.statut, SUM(lc.quantite*lc.prix_unitaire) AS total,
       p.statut AS paiement, m.libelle AS mode, l.statut AS livraison, a.quartier, a.ville,
       cl.prenom, cl.nom, lv.nom AS livreur
FROM commande c
JOIN adresse a ON a.id_adresse=c.id_adresse JOIN client cl ON cl.id_client=a.id_client
JOIN ligne_commande lc ON lc.id_commande=c.id_commande
LEFT JOIN paiement p ON p.id_commande=c.id_commande
LEFT JOIN mode_paiement m ON m.id_mode=p.id_mode
LEFT JOIN livraison l ON l.id_commande=c.id_commande
LEFT JOIN livreur lv ON lv.id_livreur=l.id_livreur
{where}
GROUP BY c.id_commande, c.date_commande, c.statut, p.statut, m.libelle, l.statut, a.quartier, a.ville,
         cl.prenom, cl.nom, lv.nom
ORDER BY c.date_commande DESC"""


@app.route("/mes-commandes")
@role_required("client")
def mes_commandes():
    cmds = q(COMMANDES_SQL.format(where="WHERE a.id_client=%s"), (client_id(),))
    return render_template("commandes.html", commandes=cmds, vue="client")


@app.route("/commande/<int:cid>")
@role_required("client", "gestionnaire", "administrateur")
def detail_commande(cid):
    if session["role"] == "client":
        ok = q("SELECT 1 FROM commande c JOIN adresse a USING(id_adresse) WHERE c.id_commande=%s AND a.id_client=%s",
               (cid, client_id()), one=True)
        if not ok:
            abort(403)
    lignes = q("SELECT pr.designation, lc.quantite, lc.prix_unitaire, lc.quantite*lc.prix_unitaire AS sous_total "
               "FROM ligne_commande lc JOIN produit pr USING(id_produit) WHERE lc.id_commande=%s", (cid,))
    return render_template("detail.html", cid=cid, lignes=lignes, total=sum(l["sous_total"] for l in lignes))


def annuler(cid):
    """Annule une commande non expediee : restitue le stock, rembourse, libere la livraison."""
    conn = db()
    try:
        n = run("UPDATE commande SET statut='annulée' WHERE id_commande=%s AND statut IN ('en attente','confirmée')",
                (cid,)).rowcount
        if n == 0:
            conn.rollback(); return False
        run("UPDATE produit p JOIN ligne_commande lc ON lc.id_produit=p.id_produit "
            "SET p.stock_actuel=p.stock_actuel+lc.quantite WHERE lc.id_commande=%s", (cid,))
        run("INSERT INTO mouvement_stock (id_produit,type,quantite) "
            "SELECT id_produit,'annulation',quantite FROM ligne_commande WHERE id_commande=%s", (cid,))
        run("UPDATE paiement SET statut='remboursé' WHERE id_commande=%s AND statut='réussi'", (cid,))
        run("UPDATE paiement SET statut='échoué' WHERE id_commande=%s AND statut='en attente'", (cid,))
        run("DELETE FROM livraison WHERE id_commande=%s AND statut='affectée'", (cid,))
        conn.commit(); return True
    except pymysql.MySQLError:
        conn.rollback(); return False


@app.route("/commande/<int:cid>/annuler", methods=["POST"])
@role_required("client", "gestionnaire")
def annuler_commande(cid):
    if session["role"] == "client" and not q(
            "SELECT 1 FROM commande c JOIN adresse a USING(id_adresse) WHERE c.id_commande=%s AND a.id_client=%s",
            (cid, client_id()), one=True):
        abort(403)
    if annuler(cid):
        flash("Commande annulée, stock restitué.", "success")
    else:
        flash("Annulation impossible (déjà expédiée ou terminée).", "danger")
    return redirect(request.referrer or url_for("index"))


# ---------- Gestionnaire ----------
@app.route("/gestion/commandes")
@role_required("gestionnaire")
def gest_commandes():
    cmds = q(COMMANDES_SQL.format(where=""))
    livreurs = q("SELECT id_livreur, nom FROM livreur ORDER BY nom")
    return render_template("commandes.html", commandes=cmds, vue="gestionnaire", livreurs=livreurs)


@app.route("/gestion/commande/<int:cid>/affecter", methods=["POST"])
@role_required("gestionnaire")
def affecter(cid):
    try:
        ok = q("SELECT 1 FROM commande WHERE id_commande=%s AND statut='confirmée'", (cid,), one=True)
        if not ok:
            raise ValueError
        run("INSERT INTO livraison (id_commande,id_livreur) VALUES (%s,%s)", (cid, request.form["livreur"]))
        db().commit(); flash("Livreur affecté.", "success")
    except (ValueError, pymysql.MySQLError):
        db().rollback(); flash("Affectation impossible (déjà affectée ?).", "danger")
    return redirect(url_for("gest_commandes"))


@app.route("/gestion/commande/<int:cid>/expedier", methods=["POST"])
@role_required("gestionnaire")
def expedier(cid):
    n = run("UPDATE livraison SET statut='expédiée', date_expedition=NOW() WHERE id_commande=%s AND statut='affectée'", (cid,)).rowcount
    if n:
        run("UPDATE commande SET statut='expédiée' WHERE id_commande=%s AND statut='confirmée'", (cid,))
        db().commit(); flash("Commande expédiée.", "success")
    else:
        db().rollback(); flash("Affectez d'abord un livreur.", "danger")
    return redirect(url_for("gest_commandes"))


@app.route("/gestion/produits", methods=["GET", "POST"])
@role_required("gestionnaire", "administrateur")
def gest_produits():
    if request.method == "POST":
        f = request.form
        try:
            vals = (f["designation"], f.get("description") or None, f["prix_vente"], f["seuil_alerte"], f["id_categorie"])
            if f.get("id"):
                run("UPDATE produit SET designation=%s, description=%s, prix_vente=%s, seuil_alerte=%s, id_categorie=%s "
                    "WHERE id_produit=%s", vals + (f["id"],))
            else:
                run("INSERT INTO produit (designation,description,prix_vente,seuil_alerte,id_categorie) VALUES (%s,%s,%s,%s,%s)", vals)
            db().commit(); flash("Produit enregistré (le stock se règle par approvisionnement).", "success")
        except pymysql.MySQLError:
            db().rollback(); flash("Données invalides (prix > 0 obligatoire).", "danger")
        return redirect(url_for("gest_produits"))
    return render_template("produits.html", produits=q(
        "SELECT p.*, c.libelle AS categorie FROM produit p JOIN categorie c USING(id_categorie) ORDER BY p.designation"),
        categories=q("SELECT * FROM categorie ORDER BY libelle"))


@app.route("/gestion/produit/<int:pid>/basculer", methods=["POST"])
@role_required("gestionnaire", "administrateur")
def basculer(pid):
    run("UPDATE produit SET actif = NOT actif WHERE id_produit=%s", (pid,)); db().commit()
    return redirect(url_for("gest_produits"))


@app.route("/gestion/categories", methods=["POST"])
@role_required("gestionnaire", "administrateur")
def ajouter_categorie():
    try:
        run("INSERT INTO categorie (libelle) VALUES (%s)", (request.form["libelle"].strip(),)); db().commit()
    except pymysql.MySQLError:
        db().rollback(); flash("Catégorie invalide ou déjà existante.", "danger")
    return redirect(url_for("gest_produits"))


@app.route("/gestion/fournisseurs", methods=["GET", "POST"])
@role_required("gestionnaire", "administrateur")
def fournisseurs():
    if request.method == "POST":
        f = request.form
        try:
            run("INSERT INTO fournisseur (nom,telephone,adresse) VALUES (%s,%s,%s)", (f["nom"], f["telephone"], f.get("adresse") or None))
            db().commit()
        except pymysql.MySQLError:
            db().rollback(); flash("Données invalides.", "danger")
        return redirect(url_for("fournisseurs"))
    return render_template("fournisseurs.html", fournisseurs=q("SELECT * FROM fournisseur ORDER BY nom"),
                           produits=q("SELECT id_produit, designation FROM produit ORDER BY designation"),
                           appros=q("SELECT a.id_appro, a.date_appro, f.nom, pr.designation, la.quantite, la.prix_achat "
                                    "FROM approvisionnement a JOIN fournisseur f USING(id_fournisseur) "
                                    "JOIN ligne_approvisionnement la USING(id_appro) JOIN produit pr USING(id_produit) "
                                    "ORDER BY a.date_appro DESC, a.id_appro DESC LIMIT 30"))


@app.route("/gestion/approvisionner", methods=["POST"])
@role_required("gestionnaire", "administrateur")
def approvisionner():
    f, conn = request.form, db()
    try:
        qte = int(f["quantite"])
        ida = run("INSERT INTO approvisionnement (id_fournisseur) VALUES (%s)", (f["fournisseur"],)).lastrowid
        run("INSERT INTO ligne_approvisionnement VALUES (%s,%s,%s,%s)", (ida, f["produit"], qte, f["prix_achat"]))
        run("UPDATE produit SET stock_actuel=stock_actuel+%s WHERE id_produit=%s", (qte, f["produit"]))
        run("INSERT INTO mouvement_stock (id_produit,type,quantite) VALUES (%s,'approvisionnement',%s)", (f["produit"], qte))
        conn.commit(); flash("Approvisionnement enregistré, stock mis à jour.", "success")
    except (ValueError, KeyError, pymysql.MySQLError):
        conn.rollback(); flash("Données invalides (quantité et prix > 0).", "danger")
    return redirect(url_for("fournisseurs"))


@app.route("/gestion/tableau-de-bord")
@role_required("gestionnaire", "administrateur")
def dashboard():
    return render_template(
        "dashboard.html",
        ca=q("SELECT DATE_FORMAT(c.date_commande,'%%Y-%%m') AS mois, SUM(lc.quantite*lc.prix_unitaire) AS ca "
             "FROM commande c JOIN ligne_commande lc USING(id_commande) WHERE c.statut='livrée' GROUP BY mois ORDER BY mois"),
        top=q("SELECT pr.designation, SUM(lc.quantite) AS qte FROM ligne_commande lc JOIN commande c USING(id_commande) "
              "JOIN produit pr USING(id_produit) WHERE c.statut<>'annulée' GROUP BY pr.id_produit, pr.designation "
              "ORDER BY qte DESC LIMIT 5"),
        faibles=q("SELECT designation, stock_actuel, seuil_alerte FROM produit WHERE actif=TRUE AND stock_actuel<=seuil_alerte"),
        modes=q("SELECT m.libelle, COUNT(*) AS n, SUM(p.montant) AS total FROM paiement p JOIN mode_paiement m USING(id_mode) "
                "WHERE p.statut='réussi' GROUP BY m.id_mode, m.libelle"))


@app.route("/gestion/journal-stock")
@role_required("gestionnaire")
def journal():
    return render_template("journal.html", mouvements=q(
        "SELECT m.date_mouvement, pr.designation, m.type, m.quantite FROM mouvement_stock m "
        "JOIN produit pr USING(id_produit) ORDER BY m.date_mouvement DESC, m.id_mouvement DESC LIMIT 200"))


# ---------- Livreur ----------
@app.route("/livreur")
@role_required("livreur")
def livreur_livraisons():
    rows = q("SELECT l.id_livraison, l.id_commande, l.statut, cl.prenom, cl.nom, cl.telephone, a.rue, a.quartier, a.ville, a.repere, "
             "p.statut AS paiement, p.montant FROM livraison l JOIN livreur lv USING(id_livreur) "
             "JOIN commande c ON c.id_commande=l.id_commande JOIN adresse a ON a.id_adresse=c.id_adresse "
             "JOIN client cl ON cl.id_client=a.id_client JOIN paiement p ON p.id_commande=c.id_commande "
             "WHERE lv.id_utilisateur=%s ORDER BY l.statut='livrée', l.id_livraison DESC", (session["uid"],))
    return render_template("livreur.html", livraisons=rows)


@app.route("/livreur/<int:lid>/livrer", methods=["POST"])
@role_required("livreur")
def livrer(lid):
    l = q("SELECT l.id_commande FROM livraison l JOIN livreur lv USING(id_livreur) "
          "WHERE l.id_livraison=%s AND lv.id_utilisateur=%s AND l.statut='expédiée'", (lid, session["uid"]), one=True)
    if not l:
        flash("Cette livraison n'est pas encore expédiée ou ne vous appartient pas.", "danger")
        return redirect(url_for("livreur_livraisons"))
    run("UPDATE livraison SET statut='livrée', date_livraison=NOW() WHERE id_livraison=%s", (lid,))
    run("UPDATE commande SET statut='livrée' WHERE id_commande=%s", (l["id_commande"],))
    run("UPDATE paiement SET statut='réussi', date_paiement=NOW() WHERE id_commande=%s AND statut='en attente'", (l["id_commande"],))
    db().commit(); flash("Livraison confirmée (encaissement enregistré si paiement à la livraison).", "success")
    return redirect(url_for("livreur_livraisons"))


# ---------- Administrateur ----------
@app.route("/admin/comptes", methods=["GET", "POST"])
@role_required("administrateur")
def admin_comptes():
    if request.method == "POST":
        f = request.form
        if f["role"] not in ("gestionnaire", "livreur", "administrateur") or len(f["password"]) < 6:
            flash("Rôle ou mot de passe invalide.", "danger")
        else:
            try:
                uid = run("INSERT INTO utilisateur (email,mot_de_passe_hash,role) VALUES (%s,%s,%s)",
                          (f["email"].strip().lower(), generate_password_hash(f["password"]), f["role"])).lastrowid
                if f["role"] == "livreur":
                    run("INSERT INTO livreur (nom,telephone,id_utilisateur) VALUES (%s,%s,%s)", (f["nom"], f["telephone"], uid))
                db().commit(); flash("Compte créé.", "success")
            except pymysql.MySQLError:
                db().rollback(); flash("E-mail déjà utilisé ou données invalides.", "danger")
        return redirect(url_for("admin_comptes"))
    return render_template("admin.html", comptes=q("SELECT id_utilisateur, email, role, date_creation FROM utilisateur ORDER BY role, email"))


if __name__ == "__main__":
    app.run(debug=True)
