# Office styling and layout

knittogether reads Word documents through Pandoc. Pandoc can tell a
heading from a paragraph, but not that someone made a line bold and 16
point. The more a Word document relies on styles rather than hand
formatting, the better it converts. This article covers setting up Word
documents and templates so that formatting survives the trip from Word
to Markdown and back. For slides, see
[`vignette("powerpoint")`](https://wyuill.github.io/knittogether/articles/powerpoint.md).

## Use Word’s built-in styles

Use Word’s own styles for everything: Title, Heading 1 to 6, Normal,
List Paragraph and Caption. Pandoc turns them into Markdown like this:

| Word style     | Markdown                  |
|----------------|---------------------------|
| Heading 1      | `#`                       |
| Heading 2      | `##`                      |
| Heading 3      | `###`                     |
| Normal         | A plain paragraph         |
| List Paragraph | A `-` or `1.` list        |
| Caption        | A figure or table caption |

If you want headings to look different, change the style (Home → Styles
→ right-click → Modify) rather than formatting each heading by hand.
Hand formatting is lost on conversion. A changed style is kept, and you
can carry it over to the output with a reference document (see below).

Some things don’t convert at all. Text boxes, SmartArt, WordArt and
shapes with text in them are dropped or flattened. Turn them into
ordinary text, or save them as an image with a caption.

In tables, avoid merged cells. Tables with long text or line breaks in
cells may need different Pandoc settings, as described in
[`vignette("extended-workflow")`](https://wyuill.github.io/knittogether/articles/extended-workflow.md).

## Add captions with Insert Caption

Add captions to images and tables with Word’s own tool: right-click the
image or table and choose Insert Caption. Pandoc then knows the caption
belongs to the image or table. A caption typed underneath as ordinary
text is just another paragraph.

## Reference documents

A reference document is a Word file whose styles Quarto copies into the
output. Point to it in the YAML of your `.qmd`:

``` yaml
format:
  docx:
    reference-doc: reference.docx
```

To make one:

1.  Start from a blank Word file, ideally one made by Quarto or Pandoc,
    so all the styles it supports are already there.
2.  Change the styles you care about. Don’t add any body text.
3.  Save it as `reference.docx` in your project or a shared template
    folder.

To stop colleagues using formatting the template doesn’t support, you
can limit them to its styles with Review → Restrict Editing.

## Callouts and other Quarto features

You can type Quarto syntax straight into Word and it will work once the
document is converted. For example, this text in a Word document becomes
a warning callout:

``` markdown
::: {.callout-warning}
# Warning!
This is a callout warning.
:::
```

It isn’t pretty to read in Word, so use it sparingly, and make callouts
from R where you can.

## Styling placeholders and fences

knittogether highlights the draft fences it writes, so they stand out in
Word. Use `fence_style` in
[`replace_placeholders()`](https://wyuill.github.io/knittogether/reference/replace_placeholders.md)
to change this to `"bold"` or `"italic"`, or `"none"` for plain text.
Placeholders themselves are plain text, so they show like any other
words. Writers can style placeholders and fences however they like to
make them easier to spot, for example in bold, highlighted, in a
character style of their own, or between ⟦ ⟧ brackets.
[`clean_markdown()`](https://wyuill.github.io/knittogether/reference/clean_markdown.md)
removes the style, formatting and brackets from placeholders and fences
when the document comes back, so none of it ends up around your R
output.

The package includes a Word document whose placeholders are styled this
way:

``` r

system.file("extdata", "placeholder_styling_example.docx", package = "knittogether")
```

A character style with Word’s Hidden font setting would hide a fence
until someone clicks ¶ on the Home tab. Think twice before doing that:
text you can’t see is easy to delete by accident, and a block that loses
a fence can’t be refreshed until it’s put back.

## Protecting fences from deletion

knittogether doesn’t stop anyone deleting a fence but does try to spot
if something has gone wrong: `clean_markdown(clear_draft = TRUE)` stops
on a broken draft block, and
[`validation_report()`](https://wyuill.github.io/knittogether/reference/validation_report.md)
lists placeholders that are missing, moved or copied. How much to
protect the fences in the first place depends on who you’re working
with, and each step up costs the writer some convenience. None of these
options is built in, but each works with the package as it is.

| Level | What | Works in | Cost |
|----|----|----|----|
| 0 | Visible fences, and ask writers not to touch them | Word, PowerPoint | Clutter on the page; relies on people remembering |
| 1 | Word’s Restrict Editing: protect the document and mark the prose as areas anyone can edit, leaving the outputs locked | Word | Fiddly for writers, and the editable areas get lost when a section is rewritten |
| 2 | A content control round each output, locked against deletion | Word | Needs the rendered `.docx` edited after rendering; Word only |

PowerPoint has no way to lock text, so there the report is the only
safeguard.

**Level 1** is set up in Word: Review → Restrict Editing, tick “Allow
only this type of editing”, choose “No changes (Read only)”, then select
the paragraphs writers may edit and tick “Everyone” under Exceptions.
Start Enforcing Protection. Selecting all the prose and none of the
outputs is the slow part, so this suits a document that goes back and
forth many times with few structural changes.

**Level 2** wraps each output in a content control (Developer → Rich
Text Content Control in Word) with “Content control cannot be deleted”
ticked. The fences stay inside the control, and Pandoc keeps the text of
a content control when it converts the document back, so knittogether
reads the block as usual.

Doing this by hand for every output is slow. Instead, edit the rendered
`.docx` after Quarto has written it, for example with the xml2 package:
find each paragraph holding a draft block and wrap it in a `w:sdt`
element with `<w:lock w:val="sdtLocked"/>`. Test it on your own
documents first. Writers can still edit the output inside the control,
and the report flags that as output changed in Word.

If your writers rarely touch the outputs, level 0 with the report is
usually enough. Use level 1 or 2 when the document passes through many
hands, or when a lost output would be costly to spot.
