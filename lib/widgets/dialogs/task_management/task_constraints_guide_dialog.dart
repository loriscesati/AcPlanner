import 'package:flutter/material.dart';
import '../../shared/dialog_frame.dart';

class TaskConstraintsGuideDialog extends StatelessWidget {
  const TaskConstraintsGuideDialog({super.key});

  static void show(BuildContext context) {
    AppDialog.show(context: context, child: const TaskConstraintsGuideDialog());
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return BaseDialogFrame(
      width: 600,
      height: 550,
      onSave: null,
      onClose: () => Navigator.pop(context),
      child: Container(
        width: 600,
        constraints: const BoxConstraints(maxHeight: 460),
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  Icons.help_outline_rounded,
                  color: colorScheme.primary,
                  size: 26,
                ),
                const SizedBox(width: 10),
                Text(
                  "GUIDA VINCOLI OPERATIVI",
                  style: TextStyle(
                    fontFamily: 'Neuropol',
                    color: colorScheme.primary,
                    fontWeight: FontWeight.w900,
                    letterSpacing: -0.5,
                    fontSize: 19,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            const Text(
              "Usa questa schermata per definire i vincoli che l'algoritmo rispetterà durante la pianificazione mensile. Ogni cantiere può essere configurato indipendentemente.",
              style: TextStyle(fontSize: 14, height: 1.5),
            ),
            const SizedBox(height: 20),
            const Text(
              "SIGNIFICATO DELLE COLONNE",
              style: TextStyle(
                fontWeight: FontWeight.bold,
                fontSize: 12,
                letterSpacing: 0.5,
                color: Colors.grey,
              ),
            ),
            const SizedBox(height: 10),
            Flexible(
              child: ListView(
                shrinkWrap: true,
                children: [
                  _buildTutorialItem(
                    "Nome cantiere",
                    "Codice identificativo del cantiere con commessa e lavorazione associata. I cantieri suddivisi in due fasi mostrano i suffissi _A e _B.",
                  ),
                  _buildTutorialItem(
                    "Ore Lavoro",
                    "Ore totali stimate per completare il cantiere. Per i cantieri suddivisi, clicca sul valore della parte _A per impostare manualmente la quota ore; la parte _B riceverà le ore rimanenti.",
                  ),
                  _buildTutorialItem(
                    "Giornate",
                    "Numero stimato di giornate lavorative, calcolato dividendo le ore totali per la capacità giornaliera della squadra. Il valore a destra indica le ore previste per l'ultimo giorno per singolo tecnico.",
                  ),
                  _buildTutorialItem(
                    "Squadra",
                    "Composizione dei tecnici per ogni giornata di lavoro, espressa come vettore (es. [2, 2, 1] = due giorni interi da 2 tecnici + un giorno da 1). Modifica i valori direttamente nel campo testo, separandoli con virgole.",
                  ),
                  _buildTutorialItem(
                    "Inizio",
                    "Data di inizio forzata: l'algoritmo avvierà il cantiere esattamente in quel giorno. Lascia vuoto per lasciare libera la pianificazione.",
                  ),
                  _buildTutorialItem(
                    "Scadenza",
                    "Data limite entro cui il cantiere deve essere completato. L'algoritmo garantisce il rispetto di questa scadenza, segnalando eventuali conflitti.",
                  ),
                  _buildTutorialItem(
                    "Tecnici/gg",
                    "Numero massimo di tecnici impiegabili nello stesso giorno su questo cantiere. Utile per rispettare vincoli di sicurezza o di spazio fisico sul sito.",
                  ),
                  _buildTutorialItem(
                    "Azioni (Dividi / Unisci)",
                    "Dividi un cantiere in due blocchi separati per pianificarli in periodi diversi del mese. Una volta diviso, usa Unisci per ripristinarlo come cantiere unico.",
                  ),
                  const SizedBox(height: 24),
                  const Text(
                    "CODICI COLORE DEL VETTORE SQUADRA",
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 12,
                      letterSpacing: 0.5,
                      color: Colors.grey,
                    ),
                  ),
                  const SizedBox(height: 12),
                  _buildColorTutorialItem(
                    "Neutro / Standard (Grigio Scuro)",
                    "Composizione della squadra standard senza l'uso di straordinari né personale in eccesso.",
                    colorScheme.onSurface,
                  ),
                  _buildColorTutorialItem(
                    "Blu (Squadra allargata)",
                    "Impostati più tecnici contemporanei rispetto alla stima teorica dell'algoritmo.",
                    colorScheme.secondary,
                  ),
                  _buildColorTutorialItem(
                    "Arancione (Straordinari)",
                    "Impostati meno tecnici rispetto al teorico, implicando l'uso di straordinari per completare le ore.",
                    const Color(0xFFE65100),
                  ),
                  _buildColorTutorialItem(
                    "Rosso (Errore di riga)",
                    "Viene evidenziato quando i vincoli del cantiere sono incoerenti (es. la data di inizio supera la data di scadenza).",
                    colorScheme.error,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTutorialItem(String title, String description) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            "• $title",
            style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
          ),
          const SizedBox(height: 2),
          Padding(
            padding: const EdgeInsets.only(left: 12),
            child: Text(
              description,
              style: const TextStyle(
                fontSize: 13,
                height: 1.3,
                color: Colors.black87,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildColorTutorialItem(
    String label,
    String description,
    Color color,
  ) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 14,
            height: 14,
            margin: const EdgeInsets.only(top: 2, right: 10),
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          ),
          Expanded(
            child: RichText(
              text: TextSpan(
                style: const TextStyle(
                  fontSize: 13,
                  color: Colors.black87,
                  height: 1.3,
                ),
                children: [
                  TextSpan(
                    text: "$label: ",
                    style: TextStyle(fontWeight: FontWeight.bold, color: color),
                  ),
                  TextSpan(text: description),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
