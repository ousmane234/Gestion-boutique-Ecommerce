-- Groupe 3 - Boutique e-commerce : requetes utiles pour l'equipe de developpement
-- A executer sur la base chargee avec 01_creation_tables.sql et 02_donnees_test.sql.
-- Les variables @... remplacent les valeurs saisies dans l'application.
-- Les ecritures (partie C) se terminent par ROLLBACK : elles ne modifient pas les donnees.
-- Dans l'application, on remplace ROLLBACK par COMMIT et @variable par %s (requete parametree).
SET NAMES utf8mb4;

SET @email = 'awa@boutique.test';
SET @client = 1;
SET @livreur = 1;
SET @categorie = 1;
SET @recherche = 'clé';

-- ========== A. CONSULTATION ==========

-- A1. Connexion : retrouver le compte (le mot de passe se verifie dans Python)
SELECT id_utilisateur, mot_de_passe_hash, role FROM utilisateur WHERE email = @email;

-- A2. Catalogue d'une categorie
SELECT id_produit, designation, prix_vente, stock_actuel
FROM produit WHERE actif = TRUE AND id_categorie = @categorie
ORDER BY designation;

-- A3. Recherche d'un produit
SELECT id_produit, designation, prix_vente, stock_actuel
FROM produit WHERE actif = TRUE AND designation LIKE CONCAT('%', @recherche, '%');

-- A4. Adresses d'un client
SELECT id_adresse, rue, quartier, ville, repere FROM adresse WHERE id_client = @client;

-- A5. Suivi des commandes d'un client, avec total, paiement et livraison
SELECT c.id_commande, c.date_commande, c.statut,
       SUM(lc.quantite * lc.prix_unitaire) AS total,
       p.statut AS paiement, l.statut AS livraison
FROM commande c
JOIN adresse a ON a.id_adresse = c.id_adresse
JOIN ligne_commande lc ON lc.id_commande = c.id_commande
LEFT JOIN paiement p ON p.id_commande = c.id_commande
LEFT JOIN livraison l ON l.id_commande = c.id_commande
WHERE a.id_client = @client
GROUP BY c.id_commande, c.date_commande, c.statut, p.statut, l.statut
ORDER BY c.date_commande DESC;

-- A6. Detail d'une commande
SELECT pr.designation, lc.quantite, lc.prix_unitaire,
       lc.quantite * lc.prix_unitaire AS sous_total
FROM ligne_commande lc JOIN produit pr ON pr.id_produit = lc.id_produit
WHERE lc.id_commande = 1;

-- A7. Gestionnaire : commandes confirmees a affecter a un livreur
SELECT c.id_commande, c.date_commande, cl.prenom, cl.nom, a.quartier, a.ville
FROM commande c
JOIN adresse a ON a.id_adresse = c.id_adresse
JOIN client cl ON cl.id_client = a.id_client
LEFT JOIN livraison l ON l.id_commande = c.id_commande
WHERE c.statut = 'confirmée' AND l.id_livraison IS NULL
ORDER BY c.date_commande;

-- A8. Livreur : mes livraisons en cours, avec le montant a encaisser
SELECT l.id_livraison, c.id_commande, cl.prenom, cl.nom, cl.telephone,
       a.rue, a.quartier, a.ville, a.repere,
       CASE WHEN p.statut = 'réussi' THEN 0 ELSE p.montant END AS a_encaisser
FROM livraison l
JOIN commande c ON c.id_commande = l.id_commande
JOIN adresse a ON a.id_adresse = c.id_adresse
JOIN client cl ON cl.id_client = a.id_client
JOIN paiement p ON p.id_commande = c.id_commande
WHERE l.id_livreur = @livreur AND l.statut <> 'livrée';

-- A9. Journal des mouvements de stock
SELECT m.date_mouvement, pr.designation, m.type, m.quantite
FROM mouvement_stock m JOIN produit pr ON pr.id_produit = m.id_produit
ORDER BY m.date_mouvement DESC, m.id_mouvement DESC;

-- ========== B. STATISTIQUES (commandes non annulees) ==========

-- B1. Chiffre d'affaires par mois (commandes livrees)
SELECT DATE_FORMAT(c.date_commande, '%Y-%m') AS mois,
       SUM(lc.quantite * lc.prix_unitaire) AS chiffre_affaires
FROM commande c JOIN ligne_commande lc ON lc.id_commande = c.id_commande
WHERE c.statut = 'livrée'
GROUP BY mois ORDER BY mois;

-- B2. Ventes par categorie
SELECT cat.libelle, SUM(lc.quantite * lc.prix_unitaire) AS ventes
FROM ligne_commande lc
JOIN commande c ON c.id_commande = lc.id_commande
JOIN produit pr ON pr.id_produit = lc.id_produit
JOIN categorie cat ON cat.id_categorie = pr.id_categorie
WHERE c.statut <> 'annulée'
GROUP BY cat.id_categorie, cat.libelle ORDER BY ventes DESC;

-- B3. Dix produits les plus vendus
SELECT pr.designation, SUM(lc.quantite) AS quantite_vendue
FROM ligne_commande lc
JOIN commande c ON c.id_commande = lc.id_commande
JOIN produit pr ON pr.id_produit = lc.id_produit
WHERE c.statut <> 'annulée'
GROUP BY pr.id_produit, pr.designation
ORDER BY quantite_vendue DESC LIMIT 10;

-- B4. Ventes par mode de paiement (paiements reussis)
SELECT m.libelle, COUNT(*) AS nombre, SUM(p.montant) AS total
FROM paiement p JOIN mode_paiement m ON m.id_mode = p.id_mode
WHERE p.statut = 'réussi'
GROUP BY m.id_mode, m.libelle ORDER BY total DESC;

-- B5. Produits sous le seuil d'alerte
SELECT designation, stock_actuel, seuil_alerte
FROM produit WHERE actif = TRUE AND stock_actuel <= seuil_alerte;

-- B6. Clients n'ayant jamais commande
SELECT cl.id_client, cl.prenom, cl.nom, cl.telephone
FROM client cl
WHERE NOT EXISTS (SELECT 1 FROM adresse a JOIN commande c ON c.id_adresse = a.id_adresse
                  WHERE a.id_client = cl.id_client);

-- B7. Produits jamais vendus (hors commandes annulees)
SELECT pr.id_produit, pr.designation
FROM produit pr
WHERE NOT EXISTS (SELECT 1 FROM ligne_commande lc JOIN commande c ON c.id_commande = lc.id_commande
                  WHERE lc.id_produit = pr.id_produit AND c.statut <> 'annulée');

-- B8. Delai moyen de livraison par livreur (en heures)
SELECT lv.nom, ROUND(AVG(TIMESTAMPDIFF(HOUR, l.date_expedition, l.date_livraison)), 1) AS delai_heures
FROM livraison l JOIN livreur lv ON lv.id_livreur = l.id_livreur
WHERE l.statut = 'livrée'
GROUP BY lv.id_livreur, lv.nom;

-- ========== C. ECRITURES (transactions) ==========

-- C1. Passer une commande payee par Wave : 2 unites du produit 3
START TRANSACTION;
INSERT INTO commande (id_adresse, statut) VALUES (1, 'confirmée');
SET @cmd = LAST_INSERT_ID();
-- Le stock n'est diminue que s'il suffit. Si ROW_COUNT() = 0 : ROLLBACK.
UPDATE produit SET stock_actuel = stock_actuel - 2 WHERE id_produit = 3 AND stock_actuel >= 2;
INSERT INTO ligne_commande (id_commande, id_produit, quantite, prix_unitaire)
SELECT @cmd, id_produit, 2, prix_vente FROM produit WHERE id_produit = 3;
INSERT INTO mouvement_stock (id_produit, type, quantite) VALUES (3, 'vente', -2);
INSERT INTO paiement (id_commande, id_mode, montant, reference_transaction, statut, date_paiement)
SELECT @cmd, 1, SUM(quantite * prix_unitaire), CONCAT('WV-', @cmd), 'réussi', NOW()
FROM ligne_commande WHERE id_commande = @cmd;
ROLLBACK;

-- C2. Annuler la commande 3 (non expediee). Si ROW_COUNT() = 0 apres le 1er UPDATE : ROLLBACK.
START TRANSACTION;
UPDATE commande SET statut = 'annulée'
WHERE id_commande = 3 AND statut IN ('en attente', 'confirmée');
UPDATE produit p JOIN ligne_commande lc ON lc.id_produit = p.id_produit
SET p.stock_actuel = p.stock_actuel + lc.quantite
WHERE lc.id_commande = 3;
INSERT INTO mouvement_stock (id_produit, type, quantite)
SELECT id_produit, 'annulation', quantite FROM ligne_commande WHERE id_commande = 3;
UPDATE paiement SET statut = 'remboursé' WHERE id_commande = 3 AND statut = 'réussi';
DELETE FROM livraison WHERE id_commande = 3 AND statut = 'affectée';
ROLLBACK;

-- C3. Expedier la commande 3
START TRANSACTION;
UPDATE livraison SET statut = 'expédiée', date_expedition = NOW()
WHERE id_commande = 3 AND statut = 'affectée';
UPDATE commande SET statut = 'expédiée' WHERE id_commande = 3 AND statut = 'confirmée';
-- C4. Remise au client et encaissement (paiement a la livraison)
UPDATE livraison SET statut = 'livrée', date_livraison = NOW()
WHERE id_commande = 3 AND statut = 'expédiée';
UPDATE commande SET statut = 'livrée' WHERE id_commande = 3 AND statut = 'expédiée';
UPDATE paiement SET statut = 'réussi', date_paiement = NOW()
WHERE id_commande = 3 AND statut = 'en attente';
ROLLBACK;

-- C5. Approvisionnement : 10 unites du produit 6 chez le fournisseur 2
START TRANSACTION;
INSERT INTO approvisionnement (id_fournisseur) VALUES (2);
SET @appro = LAST_INSERT_ID();
INSERT INTO ligne_approvisionnement VALUES (@appro, 6, 10, 5500);
UPDATE produit SET stock_actuel = stock_actuel + 10 WHERE id_produit = 6;
INSERT INTO mouvement_stock (id_produit, type, quantite) VALUES (6, 'approvisionnement', 10);
ROLLBACK;

-- C6. Desactiver un produit au lieu de le supprimer (RG5)
START TRANSACTION;
UPDATE produit SET actif = FALSE WHERE id_produit = 1;
ROLLBACK;