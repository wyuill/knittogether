# How the package fits together
#
# A writer drafts in Word, R output is filled in where they left placeholders, and the document goes back to them.
# They edit around the output and return it, and the output is refreshed without losing their edits. One round:
#
#   convert_markdown()      Word or PowerPoint to Markdown, with Pandoc.                      convert.R
#   clean_markdown()        Turn last round's filled content back into placeholders, and      clean.R
#                           tidy what Word leaves behind.
#   replace_placeholders()  Write each placeholder's content as inline R or a chunk, inside   replace.R
#                           a draft block with a marker, so the next clean_markdown() can
#                           find it again. Nothing is run here.
#   (render)                Quarto runs the code.
#   validation_report()     Follow every placeholder through the stages and say where it      validation.R,
#                           went wrong.                                                       stage-parse.R
#
# run_workflow() (workflow.R) does these in order, and keeps a copy of every stage in a round folder (rounds.R), so
# the next round's report can say what the writer changed. Running it again on the same returned file refreshes that
# round's folder rather than starting a new round.
#
# Terms used throughout:
# - placeholder: `placeholder_prefix` followed by an ID, such as placeholder_plot, where the writer wants output.
# - draft block: DRAFT_CONTENT_START ... DRAFT_CONTENT_END around filled content, so it can be found and cleared.
# - marker: the placeholder written inside its block as [placeholder_plot]{custom-style="PlaceholderMarker"}, a style
#   that can be hidden in Word. It says which placeholder a block came from when it returns.
# - round: one trip of the document to the writer and back: the file they return, and everything made from it.
# - stage: one file of a round: returned (the writer's file), converted, cleaned, filled, rendered.
#
# Elsewhere: check.R (check_markers(), diff_drafts()), split.R (split_markdown() into a Quarto site),
# pptx-formatting.R (slide breaks and backgrounds), accessibility.R (alt text and captions), and shared helpers in
# utils.R, files.R and external-tools.R (finding Pandoc and Quarto).

#' @keywords internal
"_PACKAGE"
