# Word packs

In Review, choose Bulk import to paste words or open a file. Choose My packs to browse the three offline starter packs and bookmarks. You can also open a folder and use its menu to import directly into that folder.

## Try an import

1. Open [cafe.csv](examples/cafe.csv) or [cafe.magpie](examples/cafe.magpie). Both files contain the same two English entries.
2. Check the preview and choose the entries you want. You can rename the pack, create a folder with that name, or select an existing one.
3. Bookmarking saves a snapshot of the whole pack without scheduling any reviews. Adding the selection to a folder creates one import record and uses the normal daily study limits.
4. Try the second file. Existing words retain their definitions and review history. If an entry contains a different meaning, you can opt in to append it. Each normalized word still uses a single review card.

The category at the top of a word’s detail page opens the category picker. A manual choice takes priority over automatic classification.

## Formats and limits

- **Plain text** keeps commas and quotation marks in each line. Two spreadsheet columns can be pasted with a tab between word and meaning.
- **CSV** supports UTF-8 with or without a byte order mark, quoted commas, doubled quotation marks and multiline fields. Use CSV mode for pasted comma-separated data. Tab-separated files are also supported.
- **Columns** can use the headers `word`, `meaning`, `part_of_speech`, `example` and `example_translation`. Without a header, use that order. The existing full-library CSV export includes headers and is supported.
- **Magpie** files contain a version 1 JSON document with a title, summary, author and words. See the example for field names.
- The import limit is 1,000 entries and 2 MB per file. Repeated spellings are combined in the preview. Distinct meanings are kept on separate lines.

## Privacy and sharing

AI fill is optional and runs from the preview. It requests definitions only for selected new words without meanings. Review the results before importing. Import and bookmarking work offline.

In a folder or category, open the menu and choose Share pack. CSV and Magpie files contain vocabulary, meanings, parts of speech, examples and translations. The file name uses the collection title. Review the title and study text for private details before sharing. Photos, location fields, capture history, dates and review progress are excluded. Sharing uses the iOS share sheet and requires no publishing service.

Deleting a bookmark leaves imported words intact. Deleting an import record preserves the words and folder. Clearing all learning data also removes bookmarks.

## Optional online sharing

Online sharing starts off and has no built-in server. Open Review → My packs → Online sharing to configure an existing trusted HTTPS service. Public packs use the same preview, bookmark and selected import flow as local files. Browsing does not enroll words in review.

With a publishing invitation, open a folder → Share pack → Create sharing link. Check the title, examples, meanings and optional author and description before confirming upload. Anyone with the link can read and download the pack. Only approved public submissions appear in the catalog. Manage and revoke links from Online sharing on the publishing device. Turning the feature off or clearing local study data leaves existing links active. Revocation cannot erase downloaded copies.

See the [optional service and its tests](../sharing-service/README.md).
