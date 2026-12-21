-- Donnees de test (fictives). Importer une seule fois, apres 01_creation_tables.sql
-- Mot de passe de tous les comptes : Passer123
SET NAMES utf8mb4;

INSERT INTO utilisateur (id_utilisateur, email, mot_de_passe_hash, role) VALUES
(1,'admin@boutique.test','pbkdf2:sha256:1000000$IU7ISGYHk7g7KVzY$c342a25fd829915252eab5fb01eaf3dcbd39652bf908e07edfa821bdd3eb9f48','administrateur'),
(2,'gestion@boutique.test','pbkdf2:sha256:1000000$IU7ISGYHk7g7KVzY$c342a25fd829915252eab5fb01eaf3dcbd39652bf908e07edfa821bdd3eb9f48','gestionnaire'),
(3,'livreur1@boutique.test','pbkdf2:sha256:1000000$IU7ISGYHk7g7KVzY$c342a25fd829915252eab5fb01eaf3dcbd39652bf908e07edfa821bdd3eb9f48','livreur'),
(4,'livreur2@boutique.test','pbkdf2:sha256:1000000$IU7ISGYHk7g7KVzY$c342a25fd829915252eab5fb01eaf3dcbd39652bf908e07edfa821bdd3eb9f48','livreur'),
(5,'awa@boutique.test','pbkdf2:sha256:1000000$IU7ISGYHk7g7KVzY$c342a25fd829915252eab5fb01eaf3dcbd39652bf908e07edfa821bdd3eb9f48','client'),
(6,'moussa@boutique.test','pbkdf2:sha256:1000000$IU7ISGYHk7g7KVzY$c342a25fd829915252eab5fb01eaf3dcbd39652bf908e07edfa821bdd3eb9f48','client'),
(7,'fatou@boutique.test','pbkdf2:sha256:1000000$IU7ISGYHk7g7KVzY$c342a25fd829915252eab5fb01eaf3dcbd39652bf908e07edfa821bdd3eb9f48','client');

INSERT INTO client (id_client, nom, prenom, telephone, id_utilisateur) VALUES
(1,'Ndiaye','Awa','770000001',5),
(2,'Diop','Moussa','770000002',6),
(3,'Sarr','Fatou','770000003',7);

INSERT INTO livreur (id_livreur, nom, telephone, id_utilisateur) VALUES
(1,'Ibrahima Fall','780000001',3),
(2,'Cheikh Ba','780000002',4);

INSERT INTO adresse (id_adresse, id_client, rue, quartier, ville, repere) VALUES
(1,1,'Rue 10','Médina','Dakar','Près de la grande mosquée'),
(2,2,NULL,'Liberté 6','Dakar','Face à la pharmacie'),
(3,3,'Villa 25','Grand Yoff','Dakar',NULL);

INSERT INTO categorie (id_categorie, libelle) VALUES
(1,'Téléphonie'),(2,'Informatique'),(3,'Maison');

INSERT INTO produit (id_produit, designation, description, prix_vente, id_categorie) VALUES
(1,'Smartphone 128 Go','Écran 6,5 pouces',95000,1),
(2,'Écouteurs Bluetooth','Autonomie 20 h',12000,1),
(3,'Clé USB 64 Go','USB 3.0',5000,2),
(4,'Souris sans fil','Récepteur USB',6500,2),
(5,'Ventilateur','3 vitesses',22000,3),
(6,'Bouilloire électrique','1,7 litre',9000,3);

INSERT INTO fournisseur (id_fournisseur, nom, telephone, adresse) VALUES
(1,'Sahel Distribution','338000001','Dakar Plateau'),
(2,'Teranga Import','338000002','Pikine');

INSERT INTO approvisionnement (id_appro, date_appro, id_fournisseur) VALUES
(1,'2026-10-01 09:00:00',1),
(2,'2026-10-15 10:00:00',2);

INSERT INTO ligne_approvisionnement (id_appro, id_produit, quantite, prix_achat) VALUES
(1,1,10,75000),(1,2,30,7000),(1,3,50,2800),
(2,4,20,3500),(2,5,8,15000),(2,6,4,5500);

INSERT INTO commande (id_commande, date_commande, statut, id_adresse) VALUES
(1,'2026-10-20 11:00:00','livrée',1),
(2,'2026-11-05 15:30:00','livrée',2),
(3,'2026-12-02 09:45:00','confirmée',1),
(4,'2026-12-10 18:00:00','annulée',2);

INSERT INTO ligne_commande (id_commande, id_produit, quantite, prix_unitaire) VALUES
(1,1,1,95000),(1,2,2,12000),
(2,3,3,5000),(2,5,1,22000),
(3,2,1,12000),(3,4,2,6500),
(4,6,1,9000);

INSERT INTO mode_paiement (id_mode, libelle) VALUES
(1,'Wave'),(2,'Orange Money'),(3,'Carte bancaire'),(4,'Paiement à la livraison');

INSERT INTO paiement (id_commande, id_mode, montant, reference_transaction, statut, date_paiement) VALUES
(1,1,119000,'WV-0001','réussi','2026-10-20 11:01:00'),
(2,4,37000,NULL,'réussi','2026-11-07 14:00:00'),
(3,2,25000,'OM-0003','réussi','2026-12-02 09:46:00'),
(4,3,9000,'CB-0004','échoué',NULL);

INSERT INTO livraison (id_commande, id_livreur, date_expedition, date_livraison, statut) VALUES
(1,1,'2026-10-21 08:00:00','2026-10-21 16:00:00','livrée'),
(2,2,'2026-11-06 09:00:00','2026-11-07 14:00:00','livrée'),
(3,1,NULL,NULL,'affectée');

-- Journal du stock, construit a partir des lignes ci-dessus
INSERT INTO mouvement_stock (id_produit, type, quantite, date_mouvement)
SELECT l.id_produit, 'approvisionnement', l.quantite, a.date_appro
FROM ligne_approvisionnement l JOIN approvisionnement a ON a.id_appro = l.id_appro;

INSERT INTO mouvement_stock (id_produit, type, quantite, date_mouvement)
SELECT l.id_produit, 'vente', -l.quantite, c.date_commande
FROM ligne_commande l JOIN commande c ON c.id_commande = l.id_commande;

INSERT INTO mouvement_stock (id_produit, type, quantite, date_mouvement)
SELECT l.id_produit, 'annulation', l.quantite, c.date_commande
FROM ligne_commande l JOIN commande c ON c.id_commande = l.id_commande
WHERE c.statut = 'annulée';

UPDATE produit p SET stock_actuel =
    (SELECT COALESCE(SUM(m.quantite),0) FROM mouvement_stock m WHERE m.id_produit = p.id_produit)
WHERE p.id_produit > 0;  -- requis par le mode "safe updates" de Workbench