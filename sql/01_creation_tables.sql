-- Boutique e-commerce : creation des tables (MySQL 8 / MariaDB)
-- Selectionner d'abord la base dans phpMyAdmin, puis importer ce fichier.
-- ATTENTION : ce script efface puis recree les tables.
SET NAMES utf8mb4;

DROP TABLE IF EXISTS mouvement_stock, livraison, paiement, mode_paiement,
    ligne_commande, commande, ligne_approvisionnement, approvisionnement,
    fournisseur, produit, categorie, adresse, livreur, client, utilisateur;

CREATE TABLE utilisateur (
    id_utilisateur     INT AUTO_INCREMENT PRIMARY KEY,
    email              VARCHAR(150) NOT NULL UNIQUE,
    mot_de_passe_hash  VARCHAR(255) NOT NULL,
    role               ENUM('client','gestionnaire','livreur','administrateur') NOT NULL,
    date_creation      DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;

CREATE TABLE client (
    id_client       INT AUTO_INCREMENT PRIMARY KEY,
    nom             VARCHAR(80) NOT NULL,
    prenom          VARCHAR(80) NOT NULL,
    telephone       VARCHAR(20) NOT NULL,
    id_utilisateur  INT NOT NULL UNIQUE,
    FOREIGN KEY (id_utilisateur) REFERENCES utilisateur(id_utilisateur)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;

CREATE TABLE livreur (
    id_livreur      INT AUTO_INCREMENT PRIMARY KEY,
    nom             VARCHAR(120) NOT NULL,
    telephone       VARCHAR(20) NOT NULL,
    id_utilisateur  INT NOT NULL UNIQUE,
    FOREIGN KEY (id_utilisateur) REFERENCES utilisateur(id_utilisateur)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;

CREATE TABLE adresse (
    id_adresse  INT AUTO_INCREMENT PRIMARY KEY,
    id_client   INT NOT NULL,
    rue         VARCHAR(150),
    quartier    VARCHAR(100) NOT NULL,
    ville       VARCHAR(80) NOT NULL,
    repere      VARCHAR(150),
    FOREIGN KEY (id_client) REFERENCES client(id_client)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;

CREATE TABLE categorie (
    id_categorie  INT AUTO_INCREMENT PRIMARY KEY,
    libelle       VARCHAR(80) NOT NULL UNIQUE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;

CREATE TABLE produit (
    id_produit    INT AUTO_INCREMENT PRIMARY KEY,
    designation   VARCHAR(150) NOT NULL,
    description   TEXT,
    prix_vente    DECIMAL(10,2) NOT NULL CHECK (prix_vente > 0),
    stock_actuel  INT NOT NULL DEFAULT 0 CHECK (stock_actuel >= 0),
    seuil_alerte  INT NOT NULL DEFAULT 5 CHECK (seuil_alerte >= 0),
    actif         BOOLEAN NOT NULL DEFAULT TRUE,
    id_categorie  INT NOT NULL,
    FOREIGN KEY (id_categorie) REFERENCES categorie(id_categorie)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;

CREATE TABLE fournisseur (
    id_fournisseur  INT AUTO_INCREMENT PRIMARY KEY,
    nom             VARCHAR(120) NOT NULL,
    telephone       VARCHAR(20) NOT NULL,
    adresse         VARCHAR(200)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;

CREATE TABLE approvisionnement (
    id_appro        INT AUTO_INCREMENT PRIMARY KEY,
    date_appro      DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
    id_fournisseur  INT NOT NULL,
    FOREIGN KEY (id_fournisseur) REFERENCES fournisseur(id_fournisseur)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;

CREATE TABLE ligne_approvisionnement (
    id_appro    INT NOT NULL,
    id_produit  INT NOT NULL,
    quantite    INT NOT NULL CHECK (quantite > 0),
    prix_achat  DECIMAL(10,2) NOT NULL CHECK (prix_achat > 0),
    PRIMARY KEY (id_appro, id_produit),
    FOREIGN KEY (id_appro) REFERENCES approvisionnement(id_appro) ON DELETE CASCADE,
    FOREIGN KEY (id_produit) REFERENCES produit(id_produit)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;

-- Pas de id_client ici : le client est deduit de l'adresse (3FN)
CREATE TABLE commande (
    id_commande    INT AUTO_INCREMENT PRIMARY KEY,
    date_commande  DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
    statut         ENUM('en attente','confirmée','expédiée','livrée','annulée')
                   NOT NULL DEFAULT 'en attente',
    id_adresse     INT NOT NULL,
    FOREIGN KEY (id_adresse) REFERENCES adresse(id_adresse),
    INDEX idx_commande_date (date_commande)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;

CREATE TABLE ligne_commande (
    id_commande    INT NOT NULL,
    id_produit     INT NOT NULL,
    quantite       INT NOT NULL CHECK (quantite > 0),
    prix_unitaire  DECIMAL(10,2) NOT NULL CHECK (prix_unitaire > 0),
    PRIMARY KEY (id_commande, id_produit),
    FOREIGN KEY (id_commande) REFERENCES commande(id_commande) ON DELETE CASCADE,
    FOREIGN KEY (id_produit) REFERENCES produit(id_produit)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;

CREATE TABLE mode_paiement (
    id_mode  INT AUTO_INCREMENT PRIMARY KEY,
    libelle  VARCHAR(40) NOT NULL UNIQUE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;

CREATE TABLE paiement (
    id_paiement            INT AUTO_INCREMENT PRIMARY KEY,
    id_commande            INT NOT NULL UNIQUE,
    id_mode                INT NOT NULL,
    montant                DECIMAL(12,2) NOT NULL CHECK (montant > 0),
    reference_transaction  VARCHAR(60) UNIQUE,
    statut                 ENUM('en attente','réussi','échoué','remboursé')
                           NOT NULL DEFAULT 'en attente',
    date_paiement          DATETIME,
    FOREIGN KEY (id_commande) REFERENCES commande(id_commande),
    FOREIGN KEY (id_mode) REFERENCES mode_paiement(id_mode)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;

CREATE TABLE livraison (
    id_livraison     INT AUTO_INCREMENT PRIMARY KEY,
    id_commande      INT NOT NULL UNIQUE,
    id_livreur       INT NOT NULL,
    date_expedition  DATETIME,
    date_livraison   DATETIME,
    statut           ENUM('affectée','expédiée','livrée') NOT NULL DEFAULT 'affectée',
    CHECK (date_livraison IS NULL OR
           (date_expedition IS NOT NULL AND date_livraison >= date_expedition)),
    FOREIGN KEY (id_commande) REFERENCES commande(id_commande),
    FOREIGN KEY (id_livreur) REFERENCES livreur(id_livreur)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;

-- quantite positive = entree en stock, negative = sortie
CREATE TABLE mouvement_stock (
    id_mouvement    INT AUTO_INCREMENT PRIMARY KEY,
    id_produit      INT NOT NULL,
    type            ENUM('vente','annulation','approvisionnement') NOT NULL,
    quantite        INT NOT NULL CHECK (quantite <> 0),
    date_mouvement  DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
    FOREIGN KEY (id_produit) REFERENCES produit(id_produit)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;