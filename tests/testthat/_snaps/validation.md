# the report table is stable

    Code
      print(shown, right = FALSE)
    Output
        placeholder code_status returned_status cleaned_status filled_status
      1 total       ok          ok              ok             ok           
      2 mystery     problem     warn            problem        not_run      
      3 unused      ok          problem         not_run        not_run      
        rendered_status value location
      1 warn            43    Results 
      2 not_run         <NA>  Results 
      3 not_run         <NA>  <NA>    
        notes                                                                                                                              
      1 rendered: output changed since the last round                                                                                      
      2 code: no content defined: the placeholder will show as plain text; returned: new placeholder; cleaned: lost when clearing the draft
      3 returned: content defined but the placeholder isn't in the document                                                                

