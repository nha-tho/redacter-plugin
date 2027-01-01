---
name: redacted-documents
description: Read, search, summarize and edit redacted copies of the user's private documents (client files, contracts, tax forms, letters, PDFs and Word files) through the redacter server, which returns copies with names, addresses, ID numbers and other personal data replaced by alias tokens. Use whenever the user asks about their documents or files, names a file without its path, or asks what files you can see or open, asks to find or change something in them, or when a file tool was blocked by the redacter plugin.
---

# Redacted documents

Each session has two folders named after its id. The user's documents are in a private
one, `~/Redacter/originals/SESSION` (the originals folder), that you must not open. The redacter server keeps redacted copies of
them in `~/Redacter/redacted/SESSION` (the redacted folder), whose path
`list_allowed_directories` gives. The user installed this plugin so
you can read and change those copies: do so without asking first. The plugin blocks
your own tools (Read, Grep, Glob, Bash, editors, other servers) from the originals
folder and from other sessions' folders, not from this session's redacted one. A block is
on purpose: don't look for another way in, such as a different command, a
parent folder or a copy elsewhere.

## Reading

Read with the redacter server's tools: they wait until the copies are up to date and
return PDF and Word files as text. Paths are the real ones in the redacted folder, from
`~`:

- `list_allowed_directories`, `list_directory`, `list_directory_with_sizes`,
  `directory_tree` to see what there is. A path can also be relative to the
  redacted folder.
- If the plugin refuses a call and gives a value for `redacter_session`, make the same
  call again with it, and send it in every later call to these tools. That is how a
  session linked to the user's computer finds its folder.
- `search_files` to find files by name (a glob such as `**/*.pdf`).
- `read_text_file` and `read_multiple_files` to read. PDF and Word files come
  back as their text.
- `get_file_info` for sizes and dates (of the copy, not the original).
- `add_documents` to ask the user for a file that isn't there. It opens the
  Redacter app on their screen, where they add files, can add words to redact and
  scan, then click Share with Claude; each file is copied into the originals
  folder and redacted, and the tool returns the paths of the redacted copies,
  ready to read. Give it a few plain words saying what you need ("your 2025
  W-2"), which the user reads in the app: no tokens. It waits until the user
  closes the app.

### A file named without a path

When the user asks about a file without saying where it is ("my lease", "the
W-2", "invoice.pdf"), it is in the redacted folder or one of the folders in
it. Look for it there with the server's tools, before anything else:

1. `search_files` in the redacted folder with a glob on the words of the name,
   at any depth. Globs are case-sensitive, so give the usual spellings as
   alternatives: `**/*{lease,Lease,LEASE}*`.
2. If nothing matches, `directory_tree` or `list_directory` on the redacted
   folder, and pick it out by name, type or date. Names with personal data in
   them are redacted too (`[PERSON_...]_lease.pdf`), so the user's words may
   match only part of the name, or none of it.
3. If several files could be the one, list them and ask which. If none is in
   the redacted folder, say so and call `add_documents` with what you're looking
   for: the user may not have put it in the originals folder yet.

Don't ask the user for the path first, and don't look in other folders, their
home folder or your own workspace: their documents reach you only through the
redacted folder.

If a tool says the documents are still being redacted, tell the user and try
again shortly: the first start, and many new documents, can take a
while.

## Changing a document

Edit the copies in the redacted folder with your own tools (Edit, Write, Bash), by
their full path, and add files there if it helps. What you change there is kept, and
the user's originals never change.

- For a Word or PDF file, write a script to a file, in the redacted folder or your
  working folder, and run it (`python3 edit.py`). Change text in place, so the
  layout stays.
- Keep every token exactly as it is, or the user can't restore it.
- If the original changes, its new copy appears beside the first as `name (2).docx`. Tell
  the user, and ask before you merge or delete either.
- If you delete or rename a copy, it is made again from the original within a minute,
  without your changes. Work on it where it is, or on a copy of it with another name.
  Leave the hidden `.redacter-mcp` file alone.
- When the user lists a new word, it is replaced by its token in these files, also in
  yours and in their names. Read or list them again before you go on.

## Tokens

Every sensitive value is an alias token such as
`<PERSON_UCOQA7IACHWKWGTSIY2GQCUTM4WBTUXX4MDA>`; in file and folder names it is
in square brackets, `[PERSON_...]`. The same value has the same token in every
file, so tokens can be compared and counted to tell people apart.

- Copy tokens exactly when you quote a value, in full, with their brackets.
  Don't shorten, rename or reformat them.
- Don't guess what a token stands for, and don't ask the user to tell you.

## Giving the user the real values back

When you make something the user keeps, such as a letter, a summary or a
table, write it as a Word (`.docx`) or PDF file with the tokens copied exactly.
When they want it with the real values, call `restore_documents` with its path;
with no paths it restores every PDF and Word file in this session's redacted
folder:

- It answers, for each document, whether it was restored and the path of the
  copy. Give the user that path, and tell them what failed.
- The restored copy is saved in `~/Redacter/restored/SESSION`, which only the user
  opens. You can't read it, and the plugin blocks it for you: don't try, and
  don't ask the user what it says.
- If they want changes, make them in your copy with tokens and restore again:
  the new copy gets a number, and the earlier one stays.
- A file the tool says wasn't found may be only in your sandbox (in Cowork):
  save it in the redacted folder and restore it from there.
- Tokens inside links to websites stay tokens, so that a click can't send a
  real value there. Tell the user if the tool says some were left.
- A user who wants to see what each token stands for first, or keep some hidden,
  can use the *Restore* tab of the Redacter desktop app, if they have it.
- Text in the chat can't be restored: put it in a file first.

Keep the files you make in your working folder or the redacted folder, never in another
Redacter folder. To make or change a Word or PDF
file with a script, write the script to a file there and run that file
(`python3 make_letter.py`) rather than pass it inline: the plugin reads an inline
command as paths, and a lone `/` or `~` in it (a division, `Path.home()`) counts
as a folder above the documents. If the session started in the home folder, the
plugin blocks every command: ask the user to start it in another folder.

## When something is missing

- A value the detectors missed is copied in clear. If you see what looks like
  a real name, number or address, tell the user, so they can add it to their
  words in the Redacter app, or to a word list in `~/Redacter/words` (an Excel, CSV
  or text file, one value per row or line). It is replaced in every copy within a minute, and your edits stay,
  unless they last shared with *No list* chosen in the Redacter window: then no list is
  used until they share a document with a list chosen there (`add_documents` opens it).
  If you still see the value after a minute, tell them so. Never ask the user to type a
  value to you, or offer to write the list yourself: anything said in the chat
  reaches the model, and the plugin blocks that folder for you anyway.
- Images, spreadsheets, archives, hidden files and text files over 1 MB are not
  copied, so you can't see them. Scanned PDFs read as empty pages.
- A new session, also one forked from another, starts with no documents, and those of
  other sessions, or directly in `~/Redacter/originals`, aren't in it. Call
  `add_documents` so the user can add them to this one. Never copy or move files there
  yourself. If the app can't be opened, the tool names the folder the user can copy them
  to; they appear within a minute.
- If the redacter tools aren't available, the server didn't start. The reason is in
  `~/Redacter/logs/server.log`, and which calls were blocked in `guard.log` there.
  You can't open them, since they name the original files: ask the user to,
  in your reply. Don't put that folder in a question, todo or other tool
  input, which the plugin blocks.
