/// Asks an AI chat to write lists in the format List Draw can paste (see
/// `splitTitledLists`). In English for every locale; the lists themselves
/// follow the language of the user's questions.
const listAiPrompt = '''
Turn my questions and choices into lists for a random-picker app.

Reply with one code block and nothing else. For each question:
- First line: "# " followed by a short title, 20 characters or fewer,
  with the distinctive words first. Give every list a different title.
- Then one choice per line, as plain text.
- Leave a blank line before the next question.

Rules for the choices:
- No numbers, bullets, checkboxes or quotes, and don't start a choice
  with "#".
- Keep each choice short, ideally under 30 characters.
- Keep my wording, my order and the language I write in. Don't add
  choices or merge them.
- Remove duplicates within a question, ignoring upper and lower case.
- If I give a range or a description instead of choices, write out each
  choice. If a question has fewer than two choices, ask me for more.

My questions and choices:
''';
