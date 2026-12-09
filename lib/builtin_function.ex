defmodule BuiltinFunction do
  @moduledoc """
  Module responsible for determining ExLisp built-in functions
  and compiling them to Erlang Abstract Format.
  """

  @builtin_mappings %{
    # Arithmetic
    :+ => {:+, :add},
    :- => {:-, :sub},
    :* => {:*, :mul},
    :/ => {:/, :divide},
    :"1+" => {:"1+", :one_plus},
    :_cl_1plus_ => {:"1+", :one_plus},
    :"1-" => {:"1-", :one_minus},
    :_cl_1minus_ => {:"1-", :one_minus},
    :abs => {:abs, :abs},
    :min => {:min, :min},
    :max => {:max, :max},
    :mod => {:mod, :mod},
    :rem => {:rem, :rem},
    :floor => {:floor, :floor},
    :ceiling => {:ceiling, :ceiling},
    :round => {:round, :round},
    :truncate => {:truncate, :truncate},
    :ffloor => {:ffloor, :ffloor},
    :fceiling => {:fceiling, :fceiling},
    :fround => {:fround, :fround},
    :ftruncate => {:ftruncate, :ftruncate},
    :decode_float => {:decode_float, :decode_float},
    :integer_decode_float => {:integer_decode_float, :integer_decode_float},
    :float_digits => {:float_digits, :float_digits},
    :float_precision => {:float_precision, :float_precision},
    :float_radix => {:float_radix, :float_radix},
    :float_sign => {:float_sign, :float_sign},
    :scale_float => {:scale_float, :scale_float},
    :rationalize => {:rationalize, :rationalize},
    :sqrt => {:sqrt, :sqrt},
    :exp => {:exp, :exp},
    :expt => {:expt, :expt},
    :log => {:log, :log},
    :sin => {:sin, :sin},
    :cos => {:cos, :cos},
    :tan => {:tan, :tan},
    :asin => {:asin, :asin},
    :acos => {:acos, :acos},
    :atan => {:atan, :atan},
    :sinh => {:sinh, :sinh},
    :_cl_sinh_ => {:sinh, :sinh},
    :cosh => {:cosh, :cosh},
    :_cl_cosh_ => {:cosh, :cosh},
    :tanh => {:tanh, :tanh},
    :_cl_tanh_ => {:tanh, :tanh},
    :asinh => {:asinh, :asinh},
    :_cl_asinh_ => {:asinh, :asinh},
    :acosh => {:acosh, :acosh},
    :_cl_acosh_ => {:acosh, :acosh},
    :atanh => {:atanh, :atanh},
    :_cl_atanh_ => {:atanh, :atanh},
    :cis => {:cis, :cis},
    :_cl_cis_ => {:cis, :cis},
    :conjugate => {:conjugate, :conjugate},
    :_cl_conjugate_ => {:conjugate, :conjugate},
    :phase => {:phase, :phase},
    :_cl_phase_ => {:phase, :phase},
    :gcd => {:gcd, :gcd},
    :lcm => {:lcm, :lcm},
    :numerator => {:numerator, :numerator},
    :_cl_numerator_ => {:numerator, :numerator},
    :denominator => {:denominator, :denominator},
    :_cl_denominator_ => {:denominator, :denominator},
    :rational => {:rational, :rational},
    :_cl_rational_ => {:rational, :rational},
    :complex => {:complex, :complex},
    :_cl_complex_ => {:complex, :complex},
    :realpart => {:realpart, :realpart},
    :_cl_realpart_ => {:realpart, :realpart},
    :imagpart => {:imagpart, :imagpart},
    :_cl_imagpart_ => {:imagpart, :imagpart},

    # Numeric comparisons
    := => {:=, :num_eq},
    :"/=" => {:"/=", :num_neq},
    :_cl_neq_ => {:"/=", :num_neq},
    :< => {:<, :num_lt},
    :_cl_lt_ => {:<, :num_lt},
    :<= => {:<=, :num_lte},
    :_cl_lte_ => {:<=, :num_lte},
    :> => {:>, :num_gt},
    :_cl_gt_ => {:>, :num_gt},
    :>= => {:>=, :num_gte},
    :_cl_gte_ => {:>=, :num_gte},

    # Equality and predicates
    :eq => {:eq, :eq},
    :eqt => {:eq, :eq},
    :eql => {:eql, :eql},
    :case_eql => {:case_eql, :case_eql},
    :eqlt => {:eql, :eql},
    :equal => {:equal, :equal},
    :equalt => {:equal, :equal},
    :equalp => {:equalp, :equalp},
    :atom => {:atom, :atom},
    :consp => {:consp, :consp},
    :listp => {:listp, :listp},
    :numberp => {:numberp, :numberp},
    :realp => {:realp, :realp},
    :_cl_realp_ => {:realp, :realp},
    :rationalp => {:rationalp, :rationalp},
    :_cl_rationalp_ => {:rationalp, :rationalp},
    :integerp => {:integerp, :integerp},
    :floatp => {:floatp, :floatp},
    :symbolp => {:symbolp, :symbolp},
    :keywordp => {:keywordp, :keywordp},
    :_cl_keywordp_ => {:keywordp, :keywordp},
    :stringp => {:stringp, :stringp},
    :characterp => {:characterp, :characterp},
    :functionp => {:functionp, :functionp},
    :compiled_function_p => {:compiled_function_p, :compiled_function_p},
    :_cl_compiled_function_p_ => {:compiled_function_p, :compiled_function_p},
    :"compiled-function-p" => {:compiled_function_p, :compiled_function_p},
    :complexp => {:complexp, :complexp},
    :_cl_complexp_ => {:complexp, :complexp},
    :typep => {:typep, :typep},
    :subtypep => {:subtypep, :subtypep},
    :_cl_subtypep_ => {:subtypep, :subtypep},
    :upgraded_array_element_type => {:upgraded_array_element_type, :upgraded_array_element_type},
    :_cl_upgraded_array_element_type_ =>
      {:upgraded_array_element_type, :upgraded_array_element_type},
    :"upgraded-array-element-type" =>
      {:upgraded_array_element_type, :upgraded_array_element_type},
    :upgraded_complex_part_type => {:upgraded_complex_part_type, :upgraded_complex_part_type},
    :_cl_upgraded_complex_part_type_ =>
      {:upgraded_complex_part_type, :upgraded_complex_part_type},
    :"upgraded-complex-part-type" => {:upgraded_complex_part_type, :upgraded_complex_part_type},
    :simple_string_p => {:simple_string_p, :simple_string_p},
    :_cl_simple_string_p_ => {:simple_string_p, :simple_string_p},
    :"simple-string-p" => {:simple_string_p, :simple_string_p},
    :null => {:null, :null},
    :endp => {:endp, :endp},
    :not => {:not, :not_fn},
    :zerop => {:zerop, :zerop},
    :plusp => {:plusp, :plusp},
    :minusp => {:minusp, :minusp},
    :evenp => {:evenp, :evenp},
    :oddp => {:oddp, :oddp},
    :boundp => {:boundp, :boundp},
    :fboundp => {:fboundp, :fboundp},

    # List operations
    :cons => {:cons, :cons},
    :rplaca => {:rplaca, :rplaca},
    :_cl_rplaca_ => {:rplaca, :rplaca},
    :rplacd => {:rplacd, :rplacd},
    :_cl_rplacd_ => {:rplacd, :rplacd},
    :car => {:car, :car},
    :cdr => {:cdr, :cdr},
    :first => {:first, :first},
    :rest => {:rest, :rest},
    :second => {:second, :second},
    :third => {:third, :third},
    :fourth => {:fourth, :fourth},
    :fifth => {:fifth, :fifth},
    :sixth => {:sixth, :sixth},
    :seventh => {:seventh, :seventh},
    :eighth => {:eighth, :eighth},
    :ninth => {:ninth, :ninth},
    :tenth => {:tenth, :tenth},
    :caar => {:caar, :caar},
    :cadr => {:cadr, :cadr},
    :cdar => {:cdar, :cdar},
    :cddr => {:cddr, :cddr},
    :caaar => {:caaar, :caaar},
    :caadr => {:caadr, :caadr},
    :cadar => {:cadar, :cadar},
    :caddr => {:caddr, :caddr},
    :cdaar => {:cdaar, :cdaar},
    :cdadr => {:cdadr, :cdadr},
    :cddar => {:cddar, :cddar},
    :cdddr => {:cdddr, :cdddr},
    :cadddr => {:cadddr, :cadddr},
    :caaaar => {:caaaar, :caaaar},
    :caaadr => {:caaadr, :caaadr},
    :caadar => {:caadar, :caadar},
    :caaddr => {:caaddr, :caaddr},
    :cadaar => {:cadaar, :cadaar},
    :cadadr => {:cadadr, :cadadr},
    :caddar => {:caddar, :caddar},
    :cdaaar => {:cdaaar, :cdaaar},
    :cdaadr => {:cdaadr, :cdaadr},
    :cdadar => {:cdadar, :cdadar},
    :cdaddr => {:cdaddr, :cdaddr},
    :cddaar => {:cddaar, :cddaar},
    :cddadr => {:cddadr, :cddadr},
    :cdddar => {:cdddar, :cdddar},
    :cddddr => {:cddddr, :cddddr},
    :list => {:list, :list},
    :"list*" => {:"list*", :list_star},
    :_cl_list_star_ => {:"list*", :list_star},
    :append => {:append, :append},
    :nconc => {:nconc, :nconc},
    :reverse => {:reverse, :reverse},
    :nreverse => {:nreverse, :nreverse},
    :length => {:length, :length},
    :elt => {:elt, :elt},
    :_cl_elt_ => {:elt, :elt},
    :ensure_list => {:ensure_list, :ensure_list},
    :"uiop:ensure-list" => {:ensure_list, :ensure_list},
    :"uiop.ensure-list" => {:ensure_list, :ensure_list},
    :"uiop:ensure_list" => {:ensure_list, :ensure_list},
    :"uiop.ensure_list" => {:ensure_list, :ensure_list},
    :"uiop:symbol-call" => {:uiop_symbol_call, :uiop_symbol_call},
    :"uiop.file-exists-p" => {:file_exists_p, :file_exists_p},
    :"uiop:file-exists-p" => {:file_exists_p, :file_exists_p},
    :"uiop.directory-exists-p" => {:directory_exists_p, :directory_exists_p},
    :"uiop:directory-exists-p" => {:directory_exists_p, :directory_exists_p},
    :"uiop.directory-pathname-p" => {:directory_pathname_p, :directory_pathname_p},
    :"uiop:directory-pathname-p" => {:directory_pathname_p, :directory_pathname_p},
    :"uiop.directory-files" => {:directory_files, :directory_files},
    :"uiop:directory-files" => {:directory_files, :directory_files},
    :"uiop.subdirectories" => {:subdirectories, :subdirectories},
    :"uiop:subdirectories" => {:subdirectories, :subdirectories},
    :"uiop.unix-namestring" => {:unix_namestring, :unix_namestring},
    :"uiop:unix-namestring" => {:unix_namestring, :unix_namestring},
    :"uiop.delete-file-if-exists" => {:delete_file_if_exists, :delete_file_if_exists},
    :"uiop:delete-file-if-exists" => {:delete_file_if_exists, :delete_file_if_exists},
    :"uiop.getcwd" => {:getcwd, :getcwd},
    :"uiop:getcwd" => {:getcwd, :getcwd},
    :"uiop.default-temporary-directory" =>
      {:default_temporary_directory, :default_temporary_directory},
    :"uiop:default-temporary-directory" =>
      {:default_temporary_directory, :default_temporary_directory},
    :"uiop.ensure-directory-pathname" => {:ensure_directory_pathname, :ensure_directory_pathname},
    :"uiop:ensure-directory-pathname" => {:ensure_directory_pathname, :ensure_directory_pathname},
    :"uiop:run-program" => {:run_program, :run_program},
    :"uiop:quit" => {:quit, :quit},
    :"uiop/image:print-condition-backtrace" =>
      {:print_condition_backtrace, :print_condition_backtrace},
    :"uiop/image.print-condition-backtrace" =>
      {:print_condition_backtrace, :print_condition_backtrace},
    :"swank:create-server" => {:swank_create_server, :swank_create_server},
    :"swank.create-server" => {:swank_create_server, :swank_create_server},
    :"swank:stop-server" => {:swank_stop_server, :swank_stop_server},
    :"swank.stop-server" => {:swank_stop_server, :swank_stop_server},
    :nth => {:nth, :nth},
    :nthcdr => {:nthcdr, :nthcdr},
    :last => {:last, :last},
    :butlast => {:butlast, :butlast},
    :member => {:member, :member},
    :assoc => {:assoc, :assoc},
    :assoc_if => {:assoc_if, :assoc_if},
    :_cl_assoc_if_ => {:assoc_if, :assoc_if},
    :assoc_if_not => {:assoc_if_not, :assoc_if_not},
    :_cl_assoc_if_not_ => {:assoc_if_not, :assoc_if_not},
    :rassoc => {:rassoc, :rassoc},
    :rassoc_if => {:rassoc_if, :rassoc_if},
    :_cl_rassoc_if_ => {:rassoc_if, :rassoc_if},
    :rassoc_if_not => {:rassoc_if_not, :rassoc_if_not},
    :_cl_rassoc_if_not_ => {:rassoc_if_not, :rassoc_if_not},
    :member_if => {:member_if, :member_if},
    :_cl_member_if_ => {:member_if, :member_if},
    :member_if_not => {:member_if_not, :member_if_not},
    :_cl_member_if_not_ => {:member_if_not, :member_if_not},
    :acons => {:acons, :acons},
    :pairlis => {:pairlis, :pairlis},
    :_cl_pairlis_ => {:pairlis, :pairlis},
    :make_list => {:make_list, :make_list},
    :_cl_make_list_ => {:make_list, :make_list},
    :nbutlast => {:nbutlast, :nbutlast},
    :_cl_nbutlast_ => {:nbutlast, :nbutlast},
    :copy_list => {:copy_list, :copy_list},
    :_cl_copy_list_ => {:copy_list, :copy_list},
    :copy_alist => {:copy_alist, :copy_alist},
    :_cl_copy_alist_ => {:copy_alist, :copy_alist},
    :copy_tree => {:copy_tree, :copy_tree},
    :_cl_copy_tree_ => {:copy_tree, :copy_tree},
    :revappend => {:revappend, :revappend},
    :nreconc => {:nreconc, :nreconc},
    :tree_equal => {:tree_equal, :tree_equal},
    :_cl_tree_equal_ => {:tree_equal, :tree_equal},
    :tailp => {:tailp, :tailp},
    :ldiff => {:ldiff, :ldiff},
    :list_length => {:list_length, :list_length},
    :"list-length" => {:list_length, :list_length},
    :_cl_list_length_ => {:list_length, :list_length},
    :put_plist => {:put_plist, :put_plist},
    :_cl_put_plist_ => {:put_plist, :put_plist},
    :set_nth => {:set_nth, :set_nth},
    :_cl_set_nth_ => {:set_nth, :set_nth},
    :union => {:union, :union},
    :nunion => {:nunion, :nunion},
    :_cl_nunion_ => {:nunion, :nunion},
    :intersection => {:intersection, :intersection},
    :nintersection => {:nintersection, :nintersection},
    :_cl_nintersection_ => {:nintersection, :nintersection},
    :set_difference => {:set_difference, :set_difference},
    :_cl_set_difference_ => {:set_difference, :set_difference},
    :nset_difference => {:nset_difference, :nset_difference},
    :_cl_nset_difference_ => {:nset_difference, :nset_difference},
    :set_exclusive_or => {:set_exclusive_or, :set_exclusive_or},
    :_cl_set_exclusive_or_ => {:set_exclusive_or, :set_exclusive_or},
    :nset_exclusive_or => {:nset_exclusive_or, :nset_exclusive_or},
    :_cl_nset_exclusive_or_ => {:nset_exclusive_or, :nset_exclusive_or},
    :subsetp => {:subsetp, :subsetp},
    :mapcar => {:mapcar, :mapcar},
    :mapc => {:mapc, :mapc},
    :mapcan => {:mapcan, :mapcan},
    :maplist => {:maplist, :maplist},
    :mapl => {:mapl, :mapl},
    :mapcon => {:mapcon, :mapcon},
    :remove => {:remove, :remove},
    :remove_if => {:remove_if, :remove_if},
    :_cl_remove_if_ => {:remove_if, :remove_if},
    :remove_if_not => {:remove_if_not, :remove_if_not},
    :_cl_remove_if_not_ => {:remove_if_not, :remove_if_not},
    :delete => {:delete, :remove},
    :_cl_delete_ => {:delete, :remove},
    :delete_if => {:delete_if, :remove_if},
    :_cl_delete_if_ => {:delete_if, :remove_if},
    :delete_if_not => {:delete_if_not, :remove_if_not},
    :_cl_delete_if_not_ => {:delete_if_not, :remove_if_not},
    :remove_duplicates => {:remove_duplicates, :remove_duplicates},
    :_cl_remove_duplicates_ => {:remove_duplicates, :remove_duplicates},
    :delete_duplicates => {:delete_duplicates, :delete_duplicates},
    :_cl_delete_duplicates_ => {:delete_duplicates, :delete_duplicates},
    :substitute => {:substitute, :substitute},
    :_cl_substitute_ => {:substitute, :substitute},
    :substitute_if => {:substitute_if, :substitute_if},
    :_cl_substitute_if_ => {:substitute_if, :substitute_if},
    :substitute_if_not => {:substitute_if_not, :substitute_if_not},
    :_cl_substitute_if_not_ => {:substitute_if_not, :substitute_if_not},
    :nsubstitute => {:nsubstitute, :nsubstitute},
    :_cl_nsubstitute_ => {:nsubstitute, :nsubstitute},
    :nsubstitute_if => {:nsubstitute_if, :nsubstitute_if},
    :_cl_nsubstitute_if_ => {:nsubstitute_if, :nsubstitute_if},
    :nsubstitute_if_not => {:nsubstitute_if_not, :nsubstitute_if_not},
    :_cl_nsubstitute_if_not_ => {:nsubstitute_if_not, :nsubstitute_if_not},
    :concatenate => {:concatenate, :concatenate},
    :_cl_concatenate_ => {:concatenate, :concatenate},
    :search => {:search, :search},
    :_cl_search_ => {:search, :search},
    :map_into => {:map_into, :map_into},
    :_cl_map_into_ => {:map_into, :map_into},
    :mismatch => {:mismatch, :mismatch},
    :_cl_mismatch_ => {:mismatch, :mismatch},
    :replace => {:replace, :replace},
    :_cl_replace_ => {:replace, :replace},
    :fill => {:fill, :fill},
    :_cl_fill_ => {:fill, :fill},
    :copy_seq => {:copy_seq, :copy_seq},
    :_cl_copy_seq_ => {:copy_seq, :copy_seq},
    :subseq => {:subseq, :subseq},
    :_cl_subseq_ => {:subseq, :subseq},
    :make_sequence => {:make_sequence, :make_sequence},
    :_cl_make_sequence_ => {:make_sequence, :make_sequence},
    :merge => {:merge, :merge},
    :_cl_merge_ => {:merge, :merge},
    :map => {:map, :map},
    :_cl_map_ => {:map, :map},
    :count => {:count, :count},
    :_cl_count_ => {:count, :count},
    :count_if => {:count_if, :count_if},
    :_cl_count_if_ => {:count_if, :count_if},
    :count_if_not => {:count_if_not, :count_if_not},
    :_cl_count_if_not_ => {:count_if_not, :count_if_not},
    :find => {:find, :find},
    :_cl_find_ => {:find, :find},
    :find_if => {:find_if, :find_if},
    :_cl_find_if_ => {:find_if, :find_if},
    :find_if_not => {:find_if_not, :find_if_not},
    :_cl_find_if_not_ => {:find_if_not, :find_if_not},
    :position => {:position, :position},
    :_cl_position_ => {:position, :position},
    :position_if => {:position_if, :position_if},
    :_cl_position_if_ => {:position_if, :position_if},
    :position_if_not => {:position_if_not, :position_if_not},
    :_cl_position_if_not_ => {:position_if_not, :position_if_not},
    :every => {:every, :every},
    :_cl_every_ => {:every, :every},
    :some => {:some, :some},
    :_cl_some_ => {:some, :some},
    :notany => {:notany, :notany},
    :_cl_notany_ => {:notany, :notany},
    :notevery => {:notevery, :notevery},
    :_cl_notevery_ => {:notevery, :notevery},
    :reduce => {:reduce, :reduce},
    :_cl_reduce_ => {:reduce, :reduce},
    :sort => {:sort, :sort},
    :_cl_sort_ => {:sort, :sort},
    :stable_sort => {:stable_sort, :stable_sort},
    :_cl_stable_sort_ => {:stable_sort, :stable_sort},
    :subst => {:subst, :subst},
    :_cl_subst_ => {:subst, :subst},
    :nsubst => {:nsubst, :nsubst},
    :_cl_nsubst_ => {:nsubst, :nsubst},
    :subst_if => {:subst_if, :subst_if},
    :_cl_subst_if_ => {:subst_if, :subst_if},
    :nsubst_if => {:nsubst_if, :nsubst_if},
    :_cl_nsubst_if_ => {:nsubst_if, :nsubst_if},
    :subst_if_not => {:subst_if_not, :subst_if_not},
    :_cl_subst_if_not_ => {:subst_if_not, :subst_if_not},
    :nsubst_if_not => {:nsubst_if_not, :nsubst_if_not},
    :_cl_nsubst_if_not_ => {:nsubst_if_not, :nsubst_if_not},
    :sublis => {:sublis, :sublis},
    :_cl_sublis_ => {:sublis, :sublis},
    :nsublis => {:nsublis, :nsublis},
    :_cl_nsublis_ => {:nsublis, :nsublis},
    :adjoin => {:adjoin, :adjoin},
    :_cl_adjoin_ => {:adjoin, :adjoin},
    :get_properties => {:get_properties, :get_properties},
    :_cl_get_properties_ => {:get_properties, :get_properties},
    :rem_plist => {:rem_plist, :rem_plist},
    :_cl_rem_plist_ => {:rem_plist, :rem_plist},
    :array_has_fill_pointer_p => {:array_has_fill_pointer_p, :array_has_fill_pointer_p},
    :_cl_array_has_fill_pointer_p_ => {:array_has_fill_pointer_p, :array_has_fill_pointer_p},
    :"array-has-fill-pointer-p" => {:array_has_fill_pointer_p, :array_has_fill_pointer_p},
    :adjustable_array_p => {:adjustable_array_p, :adjustable_array_p},
    :_cl_adjustable_array_p_ => {:adjustable_array_p, :adjustable_array_p},
    :"adjustable-array-p" => {:adjustable_array_p, :adjustable_array_p},

    # Hash table
    :make_hash_table => {:make_hash_table, :make_hash_table},
    :_cl_make_hash_table_ => {:make_hash_table, :make_hash_table},
    :gethash => {:gethash, :gethash},
    :gethash_mv => {:gethash_mv, :gethash_mv},
    :_cl_gethash_mv_ => {:gethash_mv, :gethash_mv},
    :remhash => {:remhash, :remhash},
    :clrhash => {:clrhash, :clrhash},
    :hash_table_count => {:hash_table_count, :hash_table_count},
    :_cl_hash_table_count_ => {:hash_table_count, :hash_table_count},
    :hash_table_p => {:hash_table_p, :hash_table_p},
    :_cl_hash_table_p_ => {:hash_table_p, :hash_table_p},
    :hash_table_keys => {:hash_table_keys, :hash_table_keys},
    :_cl_hash_table_keys_ => {:hash_table_keys, :hash_table_keys},
    :"hash-table-keys" => {:hash_table_keys, :hash_table_keys},
    :hash_table_values => {:hash_table_values, :hash_table_values},
    :_cl_hash_table_values_ => {:hash_table_values, :hash_table_values},
    :"hash-table-values" => {:hash_table_values, :hash_table_values},
    :hash_table_pairs => {:hash_table_pairs, :hash_table_pairs},
    :_cl_hash_table_pairs_ => {:hash_table_pairs, :hash_table_pairs},
    :"hash-table-pairs" => {:hash_table_pairs, :hash_table_pairs},
    :maphash => {:maphash, :maphash},
    :sxhash => {:sxhash, :sxhash},
    :_cl_sxhash_ => {:sxhash, :sxhash},

    # Array / vector
    :make_array => {:make_array, :make_array},
    :_cl_make_array_ => {:make_array, :make_array},
    :fill_pointer => {:fill_pointer, :fill_pointer},
    :_cl_fill_pointer_ => {:fill_pointer, :fill_pointer},
    :vector => {:vector, :vector},
    :aref => {:aref, :aref},
    :_cl_aref_ => {:aref, :aref},
    :svref => {:svref, :svref},
    :_cl_svref_ => {:svref, :svref},
    :bit => {:bit, :aref},
    :_cl_bit_ => {:bit, :aref},
    :sbit => {:sbit, :aref},
    :_cl_sbit_ => {:sbit, :aref},
    :arrayp => {:arrayp, :arrayp},
    :vectorp => {:vectorp, :vectorp},
    :bit_vector_p => {:bit_vector_p, :bit_vector_p},
    :_cl_bit_vector_p_ => {:bit_vector_p, :bit_vector_p},
    :"bit-vector-p" => {:bit_vector_p, :bit_vector_p},
    :simple_bit_vector_p => {:simple_bit_vector_p, :simple_bit_vector_p},
    :_cl_simple_bit_vector_p_ => {:simple_bit_vector_p, :simple_bit_vector_p},
    :"simple-bit-vector-p" => {:simple_bit_vector_p, :simple_bit_vector_p},
    :simple_vector_p => {:simple_vector_p, :simple_vector_p},
    :_cl_simple_vector_p_ => {:simple_vector_p, :simple_vector_p},
    :"simple-vector-p" => {:simple_vector_p, :simple_vector_p},
    :array_element_type => {:array_element_type, :array_element_type},
    :_cl_array_element_type_ => {:array_element_type, :array_element_type},
    :"array-element-type" => {:array_element_type, :array_element_type},
    :array_rank => {:array_rank, :array_rank},
    :_cl_array_rank_ => {:array_rank, :array_rank},
    :"array-rank" => {:array_rank, :array_rank},
    :array_displacement => {:array_displacement, :array_displacement},
    :_cl_array_displacement_ => {:array_displacement, :array_displacement},
    :"array-displacement" => {:array_displacement, :array_displacement},
    :make_array_from_contents => {:make_array_from_contents, :make_array_from_contents},
    :_cl_make_array_from_contents_ => {:make_array_from_contents, :make_array_from_contents},
    :"make-array-from-contents" => {:make_array_from_contents, :make_array_from_contents},
    :array_row_major_index => {:array_row_major_index, :array_row_major_index},
    :_cl_array_row_major_index_ => {:array_row_major_index, :array_row_major_index},
    :"array-row-major-index" => {:array_row_major_index, :array_row_major_index},
    :array_dimension => {:array_dimension, :array_dimension},
    :_cl_array_dimension_ => {:array_dimension, :array_dimension},
    :array_dimensions => {:array_dimensions, :array_dimensions},
    :_cl_array_dimensions_ => {:array_dimensions, :array_dimensions},
    :array_in_bounds_p => {:array_in_bounds_p, :array_in_bounds_p},
    :_cl_array_in_bounds_p_ => {:array_in_bounds_p, :array_in_bounds_p},
    :"array-in-bounds-p" => {:array_in_bounds_p, :array_in_bounds_p},
    :row_major_aref => {:row_major_aref, :row_major_aref},
    :_cl_row_major_aref_ => {:row_major_aref, :row_major_aref},
    :"row-major-aref" => {:row_major_aref, :row_major_aref},
    :bit_and => {:bit_and, :bit_and},
    :_cl_bit_and_ => {:bit_and, :bit_and},
    :"bit-and" => {:bit_and, :bit_and},
    :bit_ior => {:bit_ior, :bit_ior},
    :_cl_bit_ior_ => {:bit_ior, :bit_ior},
    :"bit-ior" => {:bit_ior, :bit_ior},
    :bit_xor => {:bit_xor, :bit_xor},
    :_cl_bit_xor_ => {:bit_xor, :bit_xor},
    :"bit-xor" => {:bit_xor, :bit_xor},
    :bit_eqv => {:bit_eqv, :bit_eqv},
    :_cl_bit_eqv_ => {:bit_eqv, :bit_eqv},
    :"bit-eqv" => {:bit_eqv, :bit_eqv},
    :bit_nand => {:bit_nand, :bit_nand},
    :_cl_bit_nand_ => {:bit_nand, :bit_nand},
    :"bit-nand" => {:bit_nand, :bit_nand},
    :bit_nor => {:bit_nor, :bit_nor},
    :_cl_bit_nor_ => {:bit_nor, :bit_nor},
    :"bit-nor" => {:bit_nor, :bit_nor},
    :bit_andc1 => {:bit_andc1, :bit_andc1},
    :_cl_bit_andc1_ => {:bit_andc1, :bit_andc1},
    :"bit-andc1" => {:bit_andc1, :bit_andc1},
    :bit_andc2 => {:bit_andc2, :bit_andc2},
    :_cl_bit_andc2_ => {:bit_andc2, :bit_andc2},
    :"bit-andc2" => {:bit_andc2, :bit_andc2},
    :bit_orc1 => {:bit_orc1, :bit_orc1},
    :_cl_bit_orc1_ => {:bit_orc1, :bit_orc1},
    :"bit-orc1" => {:bit_orc1, :bit_orc1},
    :bit_orc2 => {:bit_orc2, :bit_orc2},
    :_cl_bit_orc2_ => {:bit_orc2, :bit_orc2},
    :"bit-orc2" => {:bit_orc2, :bit_orc2},
    :bit_not => {:bit_not, :bit_not},
    :_cl_bit_not_ => {:bit_not, :bit_not},
    :"bit-not" => {:bit_not, :bit_not},
    :array_total_size => {:array_total_size, :array_total_size},
    :_cl_array_total_size_ => {:array_total_size, :array_total_size},
    :vector_push => {:vector_push, :vector_push},
    :_cl_vector_push_ => {:vector_push, :vector_push},
    :vector_push_extend => {:vector_push_extend, :vector_push_extend},
    :_cl_vector_push_extend_ => {:vector_push_extend, :vector_push_extend},
    :vector_pop => {:vector_pop, :vector_pop},
    :_cl_vector_pop_ => {:vector_pop, :vector_pop},
    :adjust_array => {:adjust_array, :adjust_array},
    :_cl_adjust_array_ => {:adjust_array, :adjust_array},
    :coerce => {:coerce, :coerce},
    :_cl_coerce_ => {:coerce, :coerce},

    # Structures / Objects (CLOS)
    :make_instance => {:make_instance, :make_instance},
    :_cl_make_instance_ => {:make_instance, :make_instance},
    :slot_value => {:slot_value, :slot_value},
    :_cl_slot_value_ => {:slot_value, :slot_value},
    :slot_boundp => {:slot_boundp, :slot_boundp},
    :_cl_slot_boundp_ => {:slot_boundp, :slot_boundp},
    :slot_makunbound => {:slot_makunbound, :slot_makunbound},
    :_cl_slot_makunbound_ => {:slot_makunbound, :slot_makunbound},
    :slot_exists_p => {:slot_exists_p, :slot_exists_p},
    :_cl_slot_exists_p_ => {:slot_exists_p, :slot_exists_p},
    :class_of => {:class_of, :class_of},
    :_cl_class_of_ => {:class_of, :class_of},
    :find_class => {:find_class, :find_class},
    :_cl_find_class_ => {:find_class, :find_class},
    :class_name => {:class_name, :class_name},
    :_cl_class_name_ => {:class_name, :class_name},
    :class_precedence_list => {:class_precedence_list, :class_precedence_list},
    :_cl_class_precedence_list_ => {:class_precedence_list, :class_precedence_list},
    :subclassp => {:subclassp, :subclassp},
    :_cl_subclassp_ => {:subclassp, :subclassp},
    :call_next_method => {:call_next_method, :call_next_method},
    :_cl_call_next_method_ => {:call_next_method, :call_next_method},
    :next_method_p => {:next_method_p, :next_method_p},
    :_cl_next_method_p_ => {:next_method_p, :next_method_p},

    # Strings / Characters
    :"string=" => {:"string=", :string_eq},
    :_cl_string_eq_ => {:"string=", :string_eq},
    :string_eq => {:"string=", :string_eq},
    :"string/=" => {:"string/=", :string_neq},
    :_cl_string_neq_ => {:"string/=", :string_neq},
    :string_neq => {:"string/=", :string_neq},
    :"string<" => {:"string<", :string_lt},
    :_cl_string_lt_ => {:"string<", :string_lt},
    :string_lt => {:"string<", :string_lt},
    :"string<=" => {:"string<=", :string_lte},
    :_cl_string_lte_ => {:"string<=", :string_lte},
    :string_lte => {:"string<=", :string_lte},
    :"string>" => {:"string>", :string_gt},
    :_cl_string_gt_ => {:"string>", :string_gt},
    :string_gt => {:"string>", :string_gt},
    :"string>=" => {:"string>=", :string_gte},
    :_cl_string_gte_ => {:"string>=", :string_gte},
    :string_gte => {:"string>=", :string_gte},
    :string_equal => {:string_equal, :string_equal},
    :string_not_equal => {:string_not_equal, :string_not_equal},
    :string_lessp => {:string_lessp, :string_lessp},
    :string_greaterp => {:string_greaterp, :string_greaterp},
    :string_upcase => {:string_upcase, :string_upcase},
    :string_downcase => {:string_downcase, :string_downcase},
    :string_capitalize => {:string_capitalize, :string_capitalize},
    :string_trim => {:string_trim, :string_trim},
    :string_left_trim => {:string_left_trim, :string_left_trim},
    :string_right_trim => {:string_right_trim, :string_right_trim},
    :string => {:string, :string},
    :char => {:char, :char},
    :schar => {:schar, :schar},
    :character => {:character, :character},
    :char_code => {:char_code, :char_code},
    :code_char => {:code_char, :code_char},
    :char_equal => {:char_equal, :char_equal},
    :char_not_equal => {:char_not_equal, :char_not_equal},
    :char_lessp => {:char_lessp, :char_lessp},
    :char_greaterp => {:char_greaterp, :char_greaterp},
    :char_not_greaterp => {:char_not_greaterp, :char_not_greaterp},
    :_cl_char_not_greaterp_ => {:char_not_greaterp, :char_not_greaterp},
    :"char-not-greaterp" => {:char_not_greaterp, :char_not_greaterp},
    :char_not_lessp => {:char_not_lessp, :char_not_lessp},
    :_cl_char_not_lessp_ => {:char_not_lessp, :char_not_lessp},
    :"char-not-lessp" => {:char_not_lessp, :char_not_lessp},
    :string_not_greaterp => {:string_not_greaterp, :string_not_greaterp},
    :_cl_string_not_greaterp_ => {:string_not_greaterp, :string_not_greaterp},
    :"string-not-greaterp" => {:string_not_greaterp, :string_not_greaterp},
    :string_not_lessp => {:string_not_lessp, :string_not_lessp},
    :_cl_string_not_lessp_ => {:string_not_lessp, :string_not_lessp},
    :"string-not-lessp" => {:string_not_lessp, :string_not_lessp},
    :nstring_upcase => {:nstring_upcase, :nstring_upcase},
    :_cl_nstring_upcase_ => {:nstring_upcase, :nstring_upcase},
    :"nstring-upcase" => {:nstring_upcase, :nstring_upcase},
    :nstring_downcase => {:nstring_downcase, :nstring_downcase},
    :_cl_nstring_downcase_ => {:nstring_downcase, :nstring_downcase},
    :"nstring-downcase" => {:nstring_downcase, :nstring_downcase},
    :nstring_capitalize => {:nstring_capitalize, :nstring_capitalize},
    :_cl_nstring_capitalize_ => {:nstring_capitalize, :nstring_capitalize},
    :"nstring-capitalize" => {:nstring_capitalize, :nstring_capitalize},
    :both_case_p => {:both_case_p, :both_case_p},
    :_cl_both_case_p_ => {:both_case_p, :both_case_p},
    :"both-case-p" => {:both_case_p, :both_case_p},
    :upper_case_p => {:upper_case_p, :upper_case_p},
    :_cl_upper_case_p_ => {:upper_case_p, :upper_case_p},
    :"upper-case-p" => {:upper_case_p, :upper_case_p},
    :lower_case_p => {:lower_case_p, :lower_case_p},
    :_cl_lower_case_p_ => {:lower_case_p, :lower_case_p},
    :"lower-case-p" => {:lower_case_p, :lower_case_p},
    :standard_char_p => {:standard_char_p, :standard_char_p},
    :_cl_standard_char_p_ => {:standard_char_p, :standard_char_p},
    :"standard-char-p" => {:standard_char_p, :standard_char_p},
    :char_upcase => {:char_upcase, :char_upcase},
    :char_downcase => {:char_downcase, :char_downcase},
    :alpha_char_p => {:alpha_char_p, :alpha_char_p},
    :_cl_alpha_char_p_ => {:alpha_char_p, :alpha_char_p},
    :"alpha-char-p" => {:alpha_char_p, :alpha_char_p},
    :graphic_char_p => {:graphic_char_p, :graphic_char_p},
    :_cl_graphic_char_p_ => {:graphic_char_p, :graphic_char_p},
    :"graphic-char-p" => {:graphic_char_p, :graphic_char_p},
    :digit_char_p => {:digit_char_p, :digit_char_p},
    :_cl_digit_char_p_ => {:digit_char_p, :digit_char_p},
    :"digit-char-p" => {:digit_char_p, :digit_char_p},
    :alphanumericp => {:alphanumericp, :alphanumericp},
    :char_name => {:char_name, :char_name},
    :_cl_char_name_ => {:char_name, :char_name},
    :name_char => {:name_char, :name_char},
    :_cl_name_char_ => {:name_char, :name_char},
    :digit_char => {:digit_char, :digit_char},
    :_cl_digit_char_ => {:digit_char, :digit_char},
    :char_int => {:char_int, :char_int},
    :_cl_char_int_ => {:char_int, :char_int},
    :int_char => {:int_char, :int_char},
    :_cl_int_char_ => {:int_char, :int_char},
    :make_string => {:make_string, :make_string},
    :_cl_make_string_ => {:make_string, :make_string},
    :"char=" => {:"char=", :char_eq},
    :_cl_char_eq_ => {:"char=", :char_eq},
    :char_eq => {:"char=", :char_eq},
    :"char/=" => {:"char/=", :char_neq},
    :_cl_char_neq_ => {:"char/=", :char_neq},
    :char_neq => {:"char/=", :char_neq},
    :"char<" => {:"char<", :char_lt},
    :_cl_char_lt_ => {:"char<", :char_lt},
    :char_lt => {:"char<", :char_lt},
    :"char<=" => {:"char<=", :char_lte},
    :_cl_char_lte_ => {:"char<=", :char_lte},
    :char_lte => {:"char<=", :char_lte},
    :"char>" => {:"char>", :char_gt},
    :_cl_char_gt_ => {:"char>", :char_gt},
    :char_gt => {:"char>", :char_gt},
    :"char>=" => {:"char>=", :char_gte},
    :_cl_char_gte_ => {:"char>=", :char_gte},
    :char_gte => {:"char>=", :char_gte},

    # I/O & formatting
    :print => {:print, :print},
    :prin1 => {:prin1, :prin1},
    :princ => {:princ, :princ},
    :write => {:write, :write},
    :write_to_string => {:write_to_string, :write_to_string},
    :_cl_write_to_string_ => {:write_to_string, :write_to_string},
    :prin1_to_string => {:prin1_to_string, :prin1_to_string},
    :princ_to_string => {:princ_to_string, :princ_to_string},
    :write_line => {:write_line, :write_line},
    :_cl_write_line_ => {:write_line, :write_line},
    :"write-line" => {:write_line, :write_line},
    :write_string => {:write_string, :write_string},
    :_cl_write_string_ => {:write_string, :write_string},
    :"write-string" => {:write_string, :write_string},
    :write_char => {:write_char, :write_char},
    :_cl_write_char_ => {:write_char, :write_char},
    :"write-char" => {:write_char, :write_char},
    :read => {:read, :read},
    :read_from_string => {:read_from_string, :read_from_string},
    :_cl_read_from_string_ => {:read_from_string, :read_from_string},
    :"read-from-string" => {:read_from_string, :read_from_string},
    :read_line => {:read_line, :read_line},
    :_cl_read_line_ => {:read_line, :read_line},
    :"read-line" => {:read_line, :read_line},
    :read_line_mv => {:read_line_mv, :read_line_mv},
    :_cl_read_line_mv_ => {:read_line_mv, :read_line_mv},
    :"read-line-mv" => {:read_line_mv, :read_line_mv},
    :read_char => {:read_char, :read_char},
    :_cl_read_char_ => {:read_char, :read_char},
    :"read-char" => {:read_char, :read_char},
    :unread_char => {:unread_char, :unread_char},
    :_cl_unread_char_ => {:unread_char, :unread_char},
    :"unread-char" => {:unread_char, :unread_char},
    :peek_char => {:peek_char, :peek_char},
    :_cl_peek_char_ => {:peek_char, :peek_char},
    :"peek-char" => {:peek_char, :peek_char},
    :read_sequence => {:read_sequence, :read_sequence},
    :_cl_read_sequence_ => {:read_sequence, :read_sequence},
    :"read-sequence" => {:read_sequence, :read_sequence},
    :write_sequence => {:write_sequence, :write_sequence},
    :_cl_write_sequence_ => {:write_sequence, :write_sequence},
    :"write-sequence" => {:write_sequence, :write_sequence},
    :open => {:open, :open},
    :close => {:close, :close},
    :file_length => {:file_length, :file_length},
    :_cl_file_length_ => {:file_length, :file_length},
    :"file-length" => {:file_length, :file_length},
    :file_position => {:file_position, :file_position},
    :_cl_file_position_ => {:file_position, :file_position},
    :"file-position" => {:file_position, :file_position},
    :listen => {:listen, :listen},
    :terpri => {:terpri, :terpri},
    :fresh_line => {:fresh_line, :fresh_line},
    :_cl_fresh_line_ => {:fresh_line, :fresh_line},
    :"fresh-line" => {:fresh_line, :fresh_line},
    :finish_output => {:finish_output, :finish_output},
    :_cl_finish_output_ => {:finish_output, :finish_output},
    :"finish-output" => {:finish_output, :finish_output},
    :force_output => {:force_output, :force_output},
    :_cl_force_output_ => {:force_output, :force_output},
    :"force-output" => {:force_output, :force_output},
    :clear_output => {:clear_output, :clear_output},
    :_cl_clear_output_ => {:clear_output, :clear_output},
    :"clear-output" => {:clear_output, :clear_output},
    :clear_input => {:clear_input, :clear_input},
    :_cl_clear_input_ => {:clear_input, :clear_input},
    :"clear-input" => {:clear_input, :clear_input},
    :format => {:format, :format},
    :load => {:load, :load},
    :compile_file => {:compile_file, :compile_file},
    :_cl_compile_file_ => {:compile_file, :compile_file},

    # Streams
    :streamp => {:streamp, :streamp},
    :_cl_streamp_ => {:streamp, :streamp},
    :open_stream_p => {:open_stream_p, :open_stream_p},
    :_cl_open_stream_p_ => {:open_stream_p, :open_stream_p},
    :"open-stream-p" => {:open_stream_p, :open_stream_p},
    :input_stream_p => {:input_stream_p, :input_stream_p},
    :_cl_input_stream_p_ => {:input_stream_p, :input_stream_p},
    :"input-stream-p" => {:input_stream_p, :input_stream_p},
    :output_stream_p => {:output_stream_p, :output_stream_p},
    :_cl_output_stream_p_ => {:output_stream_p, :output_stream_p},
    :"output-stream-p" => {:output_stream_p, :output_stream_p},
    :interactive_stream_p => {:interactive_stream_p, :interactive_stream_p},
    :_cl_interactive_stream_p_ => {:interactive_stream_p, :interactive_stream_p},
    :"interactive-stream-p" => {:interactive_stream_p, :interactive_stream_p},
    :stream_element_type => {:stream_element_type, :stream_element_type},
    :_cl_stream_element_type_ => {:stream_element_type, :stream_element_type},
    :"stream-element-type" => {:stream_element_type, :stream_element_type},
    :make_string_input_stream => {:make_string_input_stream, :make_string_input_stream},
    :_cl_make_string_input_stream_ => {:make_string_input_stream, :make_string_input_stream},
    :"make-string-input-stream" => {:make_string_input_stream, :make_string_input_stream},
    :make_string_output_stream => {:make_string_output_stream, :make_string_output_stream},
    :_cl_make_string_output_stream_ => {:make_string_output_stream, :make_string_output_stream},
    :"make-string-output-stream" => {:make_string_output_stream, :make_string_output_stream},
    :get_output_stream_string => {:get_output_stream_string, :get_output_stream_string},
    :_cl_get_output_stream_string_ => {:get_output_stream_string, :get_output_stream_string},
    :"get-output-stream-string" => {:get_output_stream_string, :get_output_stream_string},
    :make_broadcast_stream => {:make_broadcast_stream, :make_broadcast_stream},
    :_cl_make_broadcast_stream_ => {:make_broadcast_stream, :make_broadcast_stream},
    :"make-broadcast-stream" => {:make_broadcast_stream, :make_broadcast_stream},
    :broadcast_stream_streams => {:broadcast_stream_streams, :broadcast_stream_streams},
    :_cl_broadcast_stream_streams_ => {:broadcast_stream_streams, :broadcast_stream_streams},
    :"broadcast-stream-streams" => {:broadcast_stream_streams, :broadcast_stream_streams},
    :make_concatenated_stream => {:make_concatenated_stream, :make_concatenated_stream},
    :_cl_make_concatenated_stream_ => {:make_concatenated_stream, :make_concatenated_stream},
    :"make-concatenated-stream" => {:make_concatenated_stream, :make_concatenated_stream},
    :concatenated_stream_streams => {:concatenated_stream_streams, :concatenated_stream_streams},
    :_cl_concatenated_stream_streams_ =>
      {:concatenated_stream_streams, :concatenated_stream_streams},
    :"concatenated-stream-streams" =>
      {:concatenated_stream_streams, :concatenated_stream_streams},
    :make_two_way_stream => {:make_two_way_stream, :make_two_way_stream},
    :_cl_make_two_way_stream_ => {:make_two_way_stream, :make_two_way_stream},
    :"make-two-way-stream" => {:make_two_way_stream, :make_two_way_stream},
    :two_way_stream_input_stream => {:two_way_stream_input_stream, :two_way_stream_input_stream},
    :_cl_two_way_stream_input_stream_ =>
      {:two_way_stream_input_stream, :two_way_stream_input_stream},
    :"two-way-stream-input-stream" =>
      {:two_way_stream_input_stream, :two_way_stream_input_stream},
    :two_way_stream_output_stream =>
      {:two_way_stream_output_stream, :two_way_stream_output_stream},
    :_cl_two_way_stream_output_stream_ =>
      {:two_way_stream_output_stream, :two_way_stream_output_stream},
    :"two-way-stream-output-stream" =>
      {:two_way_stream_output_stream, :two_way_stream_output_stream},
    :make_echo_stream => {:make_echo_stream, :make_echo_stream},
    :_cl_make_echo_stream_ => {:make_echo_stream, :make_echo_stream},
    :"make-echo-stream" => {:make_echo_stream, :make_echo_stream},
    :echo_stream_input_stream => {:echo_stream_input_stream, :echo_stream_input_stream},
    :_cl_echo_stream_input_stream_ => {:echo_stream_input_stream, :echo_stream_input_stream},
    :"echo-stream-input-stream" => {:echo_stream_input_stream, :echo_stream_input_stream},
    :echo_stream_output_stream => {:echo_stream_output_stream, :echo_stream_output_stream},
    :_cl_echo_stream_output_stream_ => {:echo_stream_output_stream, :echo_stream_output_stream},
    :"echo-stream-output-stream" => {:echo_stream_output_stream, :echo_stream_output_stream},
    :make_synonym_stream => {:make_synonym_stream, :make_synonym_stream},
    :_cl_make_synonym_stream_ => {:make_synonym_stream, :make_synonym_stream},
    :"make-synonym-stream" => {:make_synonym_stream, :make_synonym_stream},
    :synonym_stream_symbol => {:synonym_stream_symbol, :synonym_stream_symbol},
    :_cl_synonym_stream_symbol_ => {:synonym_stream_symbol, :synonym_stream_symbol},
    :"synonym-stream-symbol" => {:synonym_stream_symbol, :synonym_stream_symbol},

    # Pathnames
    :pathname => {:pathname, :pathname},
    :_cl_pathname_ => {:pathname, :pathname},
    :pathnamep => {:pathnamep, :pathnamep},
    :_cl_pathnamep_ => {:pathnamep, :pathnamep},
    :make_pathname => {:make_pathname, :make_pathname},
    :_cl_make_pathname_ => {:make_pathname, :make_pathname},
    :"make-pathname" => {:make_pathname, :make_pathname},
    :pathname_host => {:pathname_host, :pathname_host},
    :_cl_pathname_host_ => {:pathname_host, :pathname_host},
    :"pathname-host" => {:pathname_host, :pathname_host},
    :pathname_device => {:pathname_device, :pathname_device},
    :_cl_pathname_device_ => {:pathname_device, :pathname_device},
    :"pathname-device" => {:pathname_device, :pathname_device},
    :pathname_directory => {:pathname_directory, :pathname_directory},
    :_cl_pathname_directory_ => {:pathname_directory, :pathname_directory},
    :"pathname-directory" => {:pathname_directory, :pathname_directory},
    :pathname_name => {:pathname_name, :pathname_name},
    :_cl_pathname_name_ => {:pathname_name, :pathname_name},
    :"pathname-name" => {:pathname_name, :pathname_name},
    :pathname_type => {:pathname_type, :pathname_type},
    :_cl_pathname_type_ => {:pathname_type, :pathname_type},
    :"pathname-type" => {:pathname_type, :pathname_type},
    :pathname_version => {:pathname_version, :pathname_version},
    :_cl_pathname_version_ => {:pathname_version, :pathname_version},
    :"pathname-version" => {:pathname_version, :pathname_version},
    :namestring => {:namestring, :namestring},
    :_cl_namestring_ => {:namestring, :namestring},
    :file_namestring => {:file_namestring, :file_namestring},
    :_cl_file_namestring_ => {:file_namestring, :file_namestring},
    :"file-namestring" => {:file_namestring, :file_namestring},
    :directory_namestring => {:directory_namestring, :directory_namestring},
    :_cl_directory_namestring_ => {:directory_namestring, :directory_namestring},
    :"directory-namestring" => {:directory_namestring, :directory_namestring},
    :host_namestring => {:host_namestring, :host_namestring},
    :_cl_host_namestring_ => {:host_namestring, :host_namestring},
    :"host-namestring" => {:host_namestring, :host_namestring},
    :enough_namestring => {:enough_namestring, :enough_namestring},
    :_cl_enough_namestring_ => {:enough_namestring, :enough_namestring},
    :"enough-namestring" => {:enough_namestring, :enough_namestring},
    :parse_namestring => {:parse_namestring, :parse_namestring},
    :_cl_parse_namestring_ => {:parse_namestring, :parse_namestring},
    :"parse-namestring" => {:parse_namestring, :parse_namestring},
    :parse_namestring_mv => {:parse_namestring_mv, :parse_namestring_mv},
    :_cl_parse_namestring_mv_ => {:parse_namestring_mv, :parse_namestring_mv},
    :"parse-namestring-mv" => {:parse_namestring_mv, :parse_namestring_mv},
    :merge_pathnames => {:merge_pathnames, :merge_pathnames},
    :_cl_merge_pathnames_ => {:merge_pathnames, :merge_pathnames},
    :"merge-pathnames" => {:merge_pathnames, :merge_pathnames},
    :truename => {:truename, :truename},
    :_cl_truename_ => {:truename, :truename},
    :probe_file => {:probe_file, :probe_file},
    :_cl_probe_file_ => {:probe_file, :probe_file},
    :"probe-file" => {:probe_file, :probe_file},
    :file_author => {:file_author, :file_author},
    :_cl_file_author_ => {:file_author, :file_author},
    :"file-author" => {:file_author, :file_author},
    :file_write_date => {:file_write_date, :file_write_date},
    :_cl_file_write_date_ => {:file_write_date, :file_write_date},
    :"file-write-date" => {:file_write_date, :file_write_date},
    :delete_file => {:delete_file, :delete_file},
    :rename_file => {:rename_file, :rename_file},
    :ensure_directories_exist => {:ensure_directories_exist, :ensure_directories_exist},
    :directory => {:directory, :directory},
    :user_homedir_pathname => {:user_homedir_pathname, :user_homedir_pathname},
    :_cl_user_homedir_pathname_ => {:user_homedir_pathname, :user_homedir_pathname},
    :"user-homedir-pathname" => {:user_homedir_pathname, :user_homedir_pathname},
    :wild_pathname_p => {:wild_pathname_p, :wild_pathname_p},
    :_cl_wild_pathname_p_ => {:wild_pathname_p, :wild_pathname_p},
    :"wild-pathname-p" => {:wild_pathname_p, :wild_pathname_p},
    :pathname_match_p => {:pathname_match_p, :pathname_match_p},
    :_cl_pathname_match_p_ => {:pathname_match_p, :pathname_match_p},
    :"pathname-match-p" => {:pathname_match_p, :pathname_match_p},
    :get_internal_real_time => {:get_internal_real_time, :get_internal_real_time},
    :_cl_get_internal_real_time_ => {:get_internal_real_time, :get_internal_real_time},
    :get_internal_run_time => {:get_internal_run_time, :get_internal_run_time},
    :_cl_get_internal_run_time_ => {:get_internal_run_time, :get_internal_run_time},
    :get_universal_time => {:get_universal_time, :get_universal_time},
    :_cl_get_universal_time_ => {:get_universal_time, :get_universal_time},

    # Symbol & package
    :gensym => {:gensym, :gensym},
    :gentemp => {:gentemp, :gentemp},
    :symbol_name => {:symbol_name, :symbol_name},
    :_cl_symbol_name_ => {:symbol_name, :symbol_name},
    :symbol_package => {:symbol_package, :symbol_package},
    :_cl_symbol_package_ => {:symbol_package, :symbol_package},
    :symbol_value => {:symbol_value, :symbol_value},
    :_cl_symbol_value_ => {:symbol_value, :symbol_value},
    :symbol_function => {:symbol_function, :symbol_function},
    :_cl_symbol_function_ => {:symbol_function, :symbol_function},
    :fdefinition => {:fdefinition, :fdefinition},
    :fmakunbound => {:fmakunbound, :fmakunbound},
    :makunbound => {:makunbound, :makunbound},
    :make_symbol => {:make_symbol, :make_symbol},
    :_cl_make_symbol_ => {:make_symbol, :make_symbol},
    :copy_symbol => {:copy_symbol, :copy_symbol},
    :_cl_copy_symbol_ => {:copy_symbol, :copy_symbol},
    :special_operator_p => {:special_operator_p, :special_operator_p},
    :_cl_special_operator_p_ => {:special_operator_p, :special_operator_p},
    :compiler_macro_function => {:compiler_macro_function, :compiler_macro_function},
    :cell_error_name => {:cell_error_name, :cell_error_name},
    :_cl_cell_error_name_ => {:cell_error_name, :cell_error_name},
    :"cell-error-name" => {:cell_error_name, :cell_error_name},
    :set => {:set, :set_symbol_value},
    :symbol_plist => {:symbol_plist, :symbol_plist},
    :_cl_symbol_plist_ => {:symbol_plist, :symbol_plist},
    :get => {:get, :get_symbol_prop},
    :remprop => {:remprop, :remprop},
    :intern => {:intern, :intern},
    :find_symbol => {:find_symbol, :find_symbol},
    :_cl_find_symbol_ => {:find_symbol, :find_symbol},
    :find_package => {:find_package, :find_package},
    :_cl_find_package_ => {:find_package, :find_package},
    :packagep => {:packagep, :packagep},
    :_cl_packagep_ => {:packagep, :packagep},
    :package_name => {:package_name, :package_name},
    :_cl_package_name_ => {:package_name, :package_name},
    :package_nicknames => {:package_nicknames, :package_nicknames},
    :_cl_package_nicknames_ => {:package_nicknames, :package_nicknames},
    :package_use_list => {:package_use_list, :package_use_list},
    :_cl_package_use_list_ => {:package_use_list, :package_use_list},
    :package_used_by_list => {:package_used_by_list, :package_used_by_list},
    :_cl_package_used_by_list_ => {:package_used_by_list, :package_used_by_list},
    :package_shadowing_symbols => {:package_shadowing_symbols, :package_shadowing_symbols},
    :_cl_package_shadowing_symbols_ => {:package_shadowing_symbols, :package_shadowing_symbols},
    :list_all_packages => {:list_all_packages, :list_all_packages},
    :_cl_list_all_packages_ => {:list_all_packages, :list_all_packages},
    :make_package => {:make_package, :make_package},
    :_cl_make_package_ => {:make_package, :make_package},
    :delete_package => {:delete_package, :delete_package},
    :_cl_delete_package_ => {:delete_package, :delete_package},
    :rename_package => {:rename_package, :rename_package},
    :_cl_rename_package_ => {:rename_package, :rename_package},
    :export => {:export, :export},
    :_cl_export_ => {:export, :export},
    :unexport => {:unexport, :unexport},
    :_cl_unexport_ => {:unexport, :unexport},
    :import => {:import, :import},
    :_cl_import_ => {:import, :import},
    :shadow => {:shadow, :shadow},
    :_cl_shadow_ => {:shadow, :shadow},
    :shadowing_import => {:shadowing_import, :shadowing_import},
    :_cl_shadowing_import_ => {:shadowing_import, :shadowing_import},
    :use_package => {:use_package, :use_package},
    :_cl_use_package_ => {:use_package, :use_package},
    :unuse_package => {:unuse_package, :unuse_package},
    :_cl_unuse_package_ => {:unuse_package, :unuse_package},
    :unintern => {:unintern, :unintern},
    :_cl_unintern_ => {:unintern, :unintern},
    :all_symbols_list => {:all_symbols_list, :all_symbols_list},
    :_cl_all_symbols_list_ => {:all_symbols_list, :all_symbols_list},
    :"all-symbols-list" => {:all_symbols_list, :all_symbols_list},
    :external_symbols_list => {:external_symbols_list, :external_symbols_list},
    :_cl_external_symbols_list_ => {:external_symbols_list, :external_symbols_list},
    :"external-symbols-list" => {:external_symbols_list, :external_symbols_list},
    :present_symbols_list => {:present_symbols_list, :present_symbols_list},
    :_cl_present_symbols_list_ => {:present_symbols_list, :present_symbols_list},
    :"present-symbols-list" => {:present_symbols_list, :present_symbols_list},
    :set_get => {:set_get, :set_get},
    :_cl_set_get_ => {:set_get, :set_get},
    :set_char => {:set_char, :set_char},
    :_cl_set_char_ => {:set_char, :set_char},

    # Readtables
    :readtablep => {:readtablep, :readtablep},
    :_cl_readtablep_ => {:readtablep, :readtablep},
    :copy_readtable => {:copy_readtable, :copy_readtable},
    :_cl_copy_readtable_ => {:copy_readtable, :copy_readtable},
    :"copy-readtable" => {:copy_readtable, :copy_readtable},
    :set_macro_character => {:set_macro_character, :set_macro_character},
    :_cl_set_macro_character_ => {:set_macro_character, :set_macro_character},
    :"set-macro-character" => {:set_macro_character, :set_macro_character},
    :get_macro_character => {:get_macro_character, :get_macro_character},
    :_cl_get_macro_character_ => {:get_macro_character, :get_macro_character},
    :"get-macro-character" => {:get_macro_character, :get_macro_character},
    :make_dispatch_macro_character =>
      {:make_dispatch_macro_character, :make_dispatch_macro_character},
    :_cl_make_dispatch_macro_character_ =>
      {:make_dispatch_macro_character, :make_dispatch_macro_character},
    :"make-dispatch-macro-character" =>
      {:make_dispatch_macro_character, :make_dispatch_macro_character},
    :set_dispatch_macro_character =>
      {:set_dispatch_macro_character, :set_dispatch_macro_character},
    :_cl_set_dispatch_macro_character_ =>
      {:set_dispatch_macro_character, :set_dispatch_macro_character},
    :"set-dispatch-macro-character" =>
      {:set_dispatch_macro_character, :set_dispatch_macro_character},
    :get_dispatch_macro_character =>
      {:get_dispatch_macro_character, :get_dispatch_macro_character},
    :_cl_get_dispatch_macro_character_ =>
      {:get_dispatch_macro_character, :get_dispatch_macro_character},
    :"get-dispatch-macro-character" =>
      {:get_dispatch_macro_character, :get_dispatch_macro_character},
    :set_syntax_from_char => {:set_syntax_from_char, :set_syntax_from_char},
    :_cl_set_syntax_from_char_ => {:set_syntax_from_char, :set_syntax_from_char},
    :"set-syntax-from-char" => {:set_syntax_from_char, :set_syntax_from_char},
    :readtable_case => {:readtable_case, :readtable_case},
    :_cl_readtable_case_ => {:readtable_case, :readtable_case},
    :"readtable-case" => {:readtable_case, :readtable_case},

    # Bitwise & math operations
    :logand => {:logand, :logand},
    :_cl_logand_ => {:logand, :logand},
    :logior => {:logior, :logior},
    :_cl_logior_ => {:logior, :logior},
    :logxor => {:logxor, :logxor},
    :_cl_logxor_ => {:logxor, :logxor},
    :lognot => {:lognot, :lognot},
    :_cl_lognot_ => {:lognot, :lognot},
    :logeqv => {:logeqv, :logeqv},
    :_cl_logeqv_ => {:logeqv, :logeqv},
    :lognand => {:lognand, :lognand},
    :_cl_lognand_ => {:lognand, :lognand},
    :lognor => {:lognor, :lognor},
    :_cl_lognor_ => {:lognor, :lognor},
    :logandc1 => {:logandc1, :logandc1},
    :_cl_logandc1_ => {:logandc1, :logandc1},
    :logandc2 => {:logandc2, :logandc2},
    :_cl_logandc2_ => {:logandc2, :logandc2},
    :logorc1 => {:logorc1, :logorc1},
    :_cl_logorc1_ => {:logorc1, :logorc1},
    :logorc2 => {:logorc2, :logorc2},
    :_cl_logorc2_ => {:logorc2, :logorc2},
    :ash => {:ash, :ash},
    :_cl_ash_ => {:ash, :ash},
    :logbitp => {:logbitp, :logbitp},
    :_cl_logbitp_ => {:logbitp, :logbitp},
    :logcount => {:logcount, :logcount},
    :_cl_logcount_ => {:logcount, :logcount},
    :integer_length => {:integer_length, :integer_length},
    :_cl_integer_length_ => {:integer_length, :integer_length},
    :isqrt => {:isqrt, :isqrt},
    :_cl_isqrt_ => {:isqrt, :isqrt},
    :byte => {:byte, :byte},
    :_cl_byte_ => {:byte, :byte},
    :ldb => {:ldb, :ldb},
    :_cl_ldb_ => {:ldb, :ldb},
    :dpb => {:dpb, :dpb},
    :_cl_dpb_ => {:dpb, :dpb},
    :boole => {:boole, :boole},
    :_cl_boole_ => {:boole, :boole},
    :logtest => {:logtest, :logtest},
    :_cl_logtest_ => {:logtest, :logtest},
    :signum => {:signum, :signum},
    :_cl_signum_ => {:signum, :signum},
    :parse_integer => {:parse_integer, :parse_integer},
    :_cl_parse_integer_ => {:parse_integer, :parse_integer},
    :random => {:random, :random},
    :_cl_random_ => {:random, :random},
    :make_random_state => {:make_random_state, :make_random_state},
    :_cl_make_random_state_ => {:make_random_state, :make_random_state},

    # Utilities, error handling & REPL history
    :eval => {:eval, :eval},
    :_cl_eval_ => {:eval, :eval},
    :compile => {:compile, :compile},
    :_cl_compile_ => {:compile, :compile},
    :documentation => {:documentation, :documentation},
    :_cl_documentation_ => {:documentation, :documentation},
    :identity => {:identity, :identity},
    :_cl_identity_ => {:identity, :identity},
    :constantly => {:constantly, :constantly},
    :_cl_constantly_ => {:constantly, :constantly},
    :complement => {:complement, :complement},
    :_cl_complement_ => {:complement, :complement},
    :values => {:values, :values},
    :_cl_values_ => {:values, :values},
    :values_list => {:values_list, :values_list},
    :_cl_values_list_ => {:values_list, :values_list},
    :funcall => {:funcall, :funcall},
    :_cl_funcall_ => {:funcall, :funcall},
    :apply => {:apply, :apply},
    :_cl_apply_ => {:apply, :apply},
    :error => {:error, :error},
    :_cl_error_ => {:error, :error},
    :cerror => {:cerror, :cerror},
    :_cl_cerror_ => {:cerror, :cerror},
    :warn => {:warn, :warn},
    :_cl_warn_ => {:warn, :warn},
    :signal => {:signal, :signal},
    :_cl_signal_ => {:signal, :signal},
    :make_condition => {:make_condition, :make_condition},
    :_cl_make_condition_ => {:make_condition, :make_condition},
    :restart_name => {:restart_name, :restart_name},
    :_cl_restart_name_ => {:restart_name, :restart_name},
    :"restart-name" => {:restart_name, :restart_name},
    :find_restart => {:find_restart, :find_restart},
    :_cl_find_restart_ => {:find_restart, :find_restart},
    :"find-restart" => {:find_restart, :find_restart},
    :compute_restarts => {:compute_restarts, :compute_restarts},
    :_cl_compute_restarts_ => {:compute_restarts, :compute_restarts},
    :"compute-restarts" => {:compute_restarts, :compute_restarts},
    :invoke_restart => {:invoke_restart, :invoke_restart},
    :_cl_invoke_restart_ => {:invoke_restart, :invoke_restart},
    :"invoke-restart" => {:invoke_restart, :invoke_restart},
    :invoke_restart_interactively =>
      {:invoke_restart_interactively, :invoke_restart_interactively},
    :_cl_invoke_restart_interactively_ =>
      {:invoke_restart_interactively, :invoke_restart_interactively},
    :"invoke-restart-interactively" =>
      {:invoke_restart_interactively, :invoke_restart_interactively},
    :abort => {:abort, :abort},
    :_cl_abort_ => {:abort, :abort},
    :continue => {:continue, :continue},
    :_cl_continue_ => {:continue, :continue},
    :muffle_warning => {:muffle_warning, :muffle_warning},
    :_cl_muffle_warning_ => {:muffle_warning, :muffle_warning},
    :"muffle-warning" => {:muffle_warning, :muffle_warning},
    :store_value => {:store_value, :store_value},
    :_cl_store_value_ => {:store_value, :store_value},
    :"store-value" => {:store_value, :store_value},
    :use_value => {:use_value, :use_value},
    :_cl_use_value_ => {:use_value, :use_value},
    :"use-value" => {:use_value, :use_value},
    :r => {:r, :r},
    :v => {:v, :v},

    # Condition Accessors
    :type_error_datum => {:type_error_datum, :type_error_datum},
    :_cl_type_error_datum_ => {:type_error_datum, :type_error_datum},
    :"type-error-datum" => {:type_error_datum, :type_error_datum},
    :type_error_expected_type => {:type_error_expected_type, :type_error_expected_type},
    :_cl_type_error_expected_type_ => {:type_error_expected_type, :type_error_expected_type},
    :"type-error-expected-type" => {:type_error_expected_type, :type_error_expected_type},
    :unbound_variable_name => {:unbound_variable_name, :unbound_variable_name},
    :_cl_unbound_variable_name_ => {:unbound_variable_name, :unbound_variable_name},
    :"unbound-variable-name" => {:unbound_variable_name, :unbound_variable_name},
    :undefined_function_name => {:undefined_function_name, :undefined_function_name},
    :_cl_undefined_function_name_ => {:undefined_function_name, :undefined_function_name},
    :"undefined-function-name" => {:undefined_function_name, :undefined_function_name},
    :stream_error_stream => {:stream_error_stream, :stream_error_stream},
    :_cl_stream_error_stream_ => {:stream_error_stream, :stream_error_stream},
    :"stream-error-stream" => {:stream_error_stream, :stream_error_stream},
    :file_error_pathname => {:file_error_pathname, :file_error_pathname},
    :_cl_file_error_pathname_ => {:file_error_pathname, :file_error_pathname},
    :"file-error-pathname" => {:file_error_pathname, :file_error_pathname},
    :package_error_package => {:package_error_package, :package_error_package},
    :_cl_package_error_package_ => {:package_error_package, :package_error_package},
    :"package-error-package" => {:package_error_package, :package_error_package},
    :arithmetic_error_operation => {:arithmetic_error_operation, :arithmetic_error_operation},
    :_cl_arithmetic_error_operation_ =>
      {:arithmetic_error_operation, :arithmetic_error_operation},
    :"arithmetic-error-operation" => {:arithmetic_error_operation, :arithmetic_error_operation},
    :arithmetic_error_operands => {:arithmetic_error_operands, :arithmetic_error_operands},
    :_cl_arithmetic_error_operands_ => {:arithmetic_error_operands, :arithmetic_error_operands},
    :"arithmetic-error-operands" => {:arithmetic_error_operands, :arithmetic_error_operands},
    :simple_condition_format_control =>
      {:simple_condition_format_control, :simple_condition_format_control},
    :_cl_simple_condition_format_control_ =>
      {:simple_condition_format_control, :simple_condition_format_control},
    :"simple-condition-format-control" =>
      {:simple_condition_format_control, :simple_condition_format_control},
    :simple_condition_format_arguments =>
      {:simple_condition_format_arguments, :simple_condition_format_arguments},
    :_cl_simple_condition_format_arguments_ =>
      {:simple_condition_format_arguments, :simple_condition_format_arguments},
    :"simple-condition-format-arguments" =>
      {:simple_condition_format_arguments, :simple_condition_format_arguments},

    # Property lists & macro expansion
    :getf => {:getf, :getf},
    :exlisp_check_key_args => {:exlisp_check_key_args, :exlisp_check_key_args},
    :macro_function => {:macro_function, :macro_function},
    :_cl_macro_function_ => {:macro_function, :macro_function},
    :macroexpand_1 => {:macroexpand_1, :macroexpand_1},
    :_cl_macroexpand_1_ => {:macroexpand_1, :macroexpand_1},
    :macroexpand => {:macroexpand, :macroexpand},
    :_cl_macroexpand_ => {:macroexpand, :macroexpand},

    # Packages & system operations
    :provide => {:provide, :provide},
    :require => {:require, :require},

    # Quicklisp & ASDF
    :quickload => {:quickload, :quickload},
    :_cl_quickload_ => {:quickload, :quickload},
    :"ql.quickload" => {:quickload, :quickload},
    :"ql:quickload" => {:quickload, :quickload},
    :"asdf.load_system" => {:quickload, :quickload},
    :"asdf:load-system" => {:quickload, :quickload},
    :system_apropos => {:system_apropos, :system_apropos},
    :"ql.system_apropos" => {:system_apropos, :system_apropos},
    :"ql:system-apropos" => {:system_apropos, :system_apropos},
    :where_is_system => {:where_is_system, :where_is_system},

    # Concurrency & BEAM/OTP
    :spawn => {:spawn, :spawn},
    :_cl_spawn_ => {:spawn, :spawn},
    :send => {:send, :send},
    :_cl_send_ => {:send, :send},
    :! => {:send, :send},
    :_cl_bang_ => {:send, :send},
    :self => {:self, :self},
    :_cl_self_ => {:self, :self},
    :receive => {:receive, :receive_msg},
    :_cl_receive_ => {:receive, :receive_msg},
    :process_alive_p => {:process_alive_p, :process_alive_p},
    :_cl_process_alive_p_ => {:process_alive_p, :process_alive_p},
    :"process-alive-p" => {:process_alive_p, :process_alive_p},
    :alivep => {:process_alive_p, :process_alive_p},
    :_cl_alivep_ => {:process_alive_p, :process_alive_p},
    :pidp => {:pidp, :pidp},
    :_cl_pidp_ => {:pidp, :pidp},
    :sleep => {:sleep, :sleep},
    :_cl_sleep_ => {:sleep, :sleep},

    # REPL & DX
    :describe => {:describe, :describe},
    :_cl_describe_ => {:describe, :describe},
    :apropos => {:apropos, :apropos},
    :_cl_apropos_ => {:apropos, :apropos},
    :apropos_list => {:apropos_list, :apropos_list},
    :_cl_apropos_list_ => {:apropos_list, :apropos_list},
    :"apropos-list" => {:apropos_list, :apropos_list},
    :inspect => {:inspect, :describe},
    :_cl_inspect_ => {:inspect, :describe},
    :room => {:room, :room},
    :_cl_room_ => {:room, :room},
    :"ql.where_is_system" => {:where_is_system, :where_is_system},
    :"ql:where-is-system" => {:where_is_system, :where_is_system},
    :ql_uninstall => {:ql_uninstall, :ql_uninstall},
    :"ql.uninstall" => {:ql_uninstall, :ql_uninstall},
    :"ql:uninstall" => {:ql_uninstall, :ql_uninstall},
    :find_system => {:asdf_find_system, :asdf_find_system},
    :asdf_find_system => {:asdf_find_system, :asdf_find_system},
    :"asdf.find_system" => {:asdf_find_system, :asdf_find_system},
    :"asdf:find-system" => {:asdf_find_system, :asdf_find_system},
    :"asdf.component-pathname" => {:asdf_component_pathname, :asdf_component_pathname},
    :"asdf:component-pathname" => {:asdf_component_pathname, :asdf_component_pathname},
    :system_source_directory => {:asdf_system_source_directory, :asdf_system_source_directory},
    :asdf_system_source_directory =>
      {:asdf_system_source_directory, :asdf_system_source_directory},
    :"asdf.system_source_directory" =>
      {:asdf_system_source_directory, :asdf_system_source_directory},
    :"asdf:system-source-directory" =>
      {:asdf_system_source_directory, :asdf_system_source_directory},
    :system_relative_pathname => {:asdf_system_relative_pathname, :asdf_system_relative_pathname},
    :asdf_system_relative_pathname =>
      {:asdf_system_relative_pathname, :asdf_system_relative_pathname},
    :"asdf.system_relative_pathname" =>
      {:asdf_system_relative_pathname, :asdf_system_relative_pathname},
    :"asdf:system-relative-pathname" =>
      {:asdf_system_relative_pathname, :asdf_system_relative_pathname},

    # Hex.pm
    :hex_install => {:hex_install, :hex_install},
    :_cl_hex_install_ => {:hex_install, :hex_install},
    :"hex.install" => {:hex_install, :hex_install},
    :"hex:install" => {:hex_install, :hex_install},
    :hex_search => {:hex_search, :hex_search},
    :_cl_hex_search_ => {:hex_search, :hex_search},
    :"hex.search" => {:hex_search, :hex_search},
    :"hex:search" => {:hex_search, :hex_search},
    :hex_info => {:hex_info, :hex_info},
    :_cl_hex_info_ => {:hex_info, :hex_info},
    :"hex.info" => {:hex_info, :hex_info},
    :"hex:info" => {:hex_info, :hex_info},
    :hex_where_is_package => {:hex_where_is_package, :hex_where_is_package},
    :_cl_hex_where_is_package_ => {:hex_where_is_package, :hex_where_is_package},
    :"hex.where_is_package" => {:hex_where_is_package, :hex_where_is_package},
    :"hex:where_is_package" => {:hex_where_is_package, :hex_where_is_package},
    :"hex:where-is-package" => {:hex_where_is_package, :hex_where_is_package},

    # SBCL quit & exit
    :quit => {:quit, :quit},
    :_cl_quit_ => {:quit, :quit},
    :exit => {:quit, :quit},
    :_cl_exit_ => {:quit, :quit},
    :"sb-ext:quit" => {:quit, :quit},
    :"sb_ext:quit" => {:quit, :quit},
    :"sb-ext.quit" => {:quit, :quit},
    :"sb_ext.quit" => {:quit, :quit},
    :"sb-ext::quit" => {:quit, :quit},
    :"sb_ext::quit" => {:quit, :quit},
    :"sb-ext:exit" => {:quit, :quit},
    :"sb_ext:exit" => {:quit, :quit},
    :"sb-ext.exit" => {:quit, :quit},
    :"sb_ext.exit" => {:quit, :quit},
    :"sb-ext::exit" => {:quit, :quit},
    :"sb_ext::exit" => {:quit, :quit},

    # SBCL SB-THREAD
    :make_thread => {:make_thread, :make_thread},
    :"make-thread" => {:make_thread, :make_thread},
    :join_thread => {:join_thread, :join_thread},
    :"join-thread" => {:join_thread, :join_thread},
    :thread_alive_p => {:thread_alive_p, :thread_alive_p},
    :"thread-alive-p" => {:thread_alive_p, :thread_alive_p},
    :thread_p => {:thread_p, :thread_p},
    :"thread-p" => {:thread_p, :thread_p},
    :current_thread => {:current_thread, :current_thread},
    :"current-thread" => {:current_thread, :current_thread},
    :"main-thread" => {:main_thread, :main_thread},
    :"main-thread-p" => {:main_thread_p, :main_thread_p},
    :thread_name => {:thread_name, :thread_name},
    :"thread-name" => {:thread_name, :thread_name},
    :list_all_threads => {:list_all_threads, :list_all_threads},
    :"list-all-threads" => {:list_all_threads, :list_all_threads},
    :destroy_thread => {:destroy_thread, :destroy_thread},
    :"destroy-thread" => {:destroy_thread, :destroy_thread},
    :terminate_thread => {:destroy_thread, :destroy_thread},
    :"terminate-thread" => {:destroy_thread, :destroy_thread},
    :thread_yield => {:thread_yield, :thread_yield},
    :"thread-yield" => {:thread_yield, :thread_yield},
    :make_mutex => {:make_mutex, :make_mutex},
    :"make-mutex" => {:make_mutex, :make_mutex},
    :mutex_p => {:mutex_p, :mutex_p},
    :"mutex-p" => {:mutex_p, :mutex_p},
    :grab_mutex => {:grab_mutex, :grab_mutex},
    :"grab-mutex" => {:grab_mutex, :grab_mutex},
    :get_mutex => {:grab_mutex, :grab_mutex},
    :"get-mutex" => {:grab_mutex, :grab_mutex},
    :release_mutex => {:release_mutex, :release_mutex},
    :"release-mutex" => {:release_mutex, :release_mutex},
    :mutex_name => {:mutex_name, :mutex_name},
    :"mutex-name" => {:mutex_name, :mutex_name},
    :mutex_value => {:mutex_value, :mutex_value},
    :"mutex-value" => {:mutex_value, :mutex_value},
    :mutex_owner => {:mutex_owner, :mutex_owner},
    :"mutex-owner" => {:mutex_owner, :mutex_owner},
    :"holding-mutex-p" => {:holding_mutex_p, :holding_mutex_p},
    :make_semaphore => {:make_semaphore, :make_semaphore},
    :"make-semaphore" => {:make_semaphore, :make_semaphore},
    :semaphore_p => {:semaphore_p, :semaphore_p},
    :"semaphore-p" => {:semaphore_p, :semaphore_p},
    :"semaphore-name" => {:semaphore_name, :semaphore_name},
    :"semaphore-count" => {:semaphore_count, :semaphore_count},
    :wait_on_semaphore => {:wait_on_semaphore, :wait_on_semaphore},
    :"wait-on-semaphore" => {:wait_on_semaphore, :wait_on_semaphore},
    :"try-semaphore" => {:try_semaphore, :try_semaphore},
    :signal_semaphore => {:signal_semaphore, :signal_semaphore},
    :"signal-semaphore" => {:signal_semaphore, :signal_semaphore},

    # SBCL SB-EXT & SB-POSIX
    :posix_getenv => {:posix_getenv, :posix_getenv},
    :"posix-getenv" => {:posix_getenv, :posix_getenv},
    :run_program => {:run_program, :run_program},
    :"run-program" => {:run_program, :run_program},
    :process_exit_code => {:process_exit_code, :process_exit_code},
    :"process-exit-code" => {:process_exit_code, :process_exit_code},
    :process_p => {:process_p, :process_p},
    :"process-p" => {:process_p, :process_p},
    :"process-pid" => {:process_pid, :process_pid},
    :"process-status" => {:process_status, :process_status},
    :"process-output" => {:process_output, :process_output},
    :"process-error" => {:process_error, :process_error},
    :process_kill => {:process_kill, :process_kill},
    :"process-kill" => {:process_kill, :process_kill},
    :process_wait => {:process_wait, :process_wait},
    :"process-wait" => {:process_wait, :process_wait},
    :process_close => {:process_close, :process_close},
    :"process-close" => {:process_close, :process_close},
    :gc => {:sb_ext_gc, :sb_ext_gc},
    :sb_ext_gc => {:sb_ext_gc, :sb_ext_gc},
    :bytes_consed_between_gcs => {:bytes_consed_between_gcs, :bytes_consed_between_gcs},
    :"bytes-consed-between-gcs" => {:bytes_consed_between_gcs, :bytes_consed_between_gcs},
    :get_time_of_day => {:get_time_of_day, :get_time_of_day},
    :"get-time-of-day" => {:get_time_of_day, :get_time_of_day},
    :"native-namestring" => {:native_namestring, :native_namestring},
    :"native-pathname" => {:native_pathname, :native_pathname},
    :"posix-environ" => {:posix_environ, :posix_environ},
    :getenv => {:posix_getenv, :posix_getenv},
    :setenv => {:sb_posix_setenv, :sb_posix_setenv},
    :sb_posix_setenv => {:sb_posix_setenv, :sb_posix_setenv},
    :"sb-posix:setenv" => {:sb_posix_setenv, :sb_posix_setenv},
    :unsetenv => {:sb_posix_unsetenv, :sb_posix_unsetenv},
    :sb_posix_unsetenv => {:sb_posix_unsetenv, :sb_posix_unsetenv},
    :"sb-posix:unsetenv" => {:sb_posix_unsetenv, :sb_posix_unsetenv},
    :getcwd => {:posix_getcwd, :posix_getcwd},
    :getpid => {:posix_getpid, :posix_getpid},
    :getuid => {:posix_getuid, :posix_getuid},
    :getgid => {:posix_getgid, :posix_getgid},
    :chdir => {:posix_chdir, :posix_chdir},

    # Remaining Common Lisp compatibility library
    :byte_size => {:byte_size, :byte_size},
    :byte_position => {:byte_position, :byte_position},
    :ldb_test => {:ldb_test, :ldb_test},
    :mask_field => {:mask_field, :mask_field},
    :deposit_field => {:deposit_field, :deposit_field},
    :encode_universal_time => {:encode_universal_time, :encode_universal_time},
    :decode_universal_time => {:decode_universal_time, :decode_universal_time},
    :get_decoded_time => {:get_decoded_time, :get_decoded_time},
    :read_byte => {:read_byte, :read_byte},
    :write_byte => {:write_byte, :write_byte},
    :read_char_no_hang => {:read_char_no_hang, :read_char_no_hang},
    :file_string_length => {:file_string_length, :file_string_length},
    :stream_external_format => {:stream_external_format, :stream_external_format},
    :pprint => {:pprint, :pprint},
    :pprint_dispatch => {:pprint_dispatch, :pprint_dispatch},
    :copy_pprint_dispatch => {:copy_pprint_dispatch, :copy_pprint_dispatch},
    :set_pprint_dispatch => {:set_pprint_dispatch, :set_pprint_dispatch},
    :pprint_exit_if_list_exhausted =>
      {:pprint_exit_if_list_exhausted, :pprint_exit_if_list_exhausted},
    :pprint_fill => {:pprint_fill, :pprint_fill},
    :pprint_indent => {:pprint_indent, :pprint_indent},
    :pprint_linear => {:pprint_linear, :pprint_linear},
    :pprint_logical_block => {:pprint_logical_block, :pprint_logical_block},
    :pprint_newline => {:pprint_newline, :pprint_newline},
    :pprint_pop => {:pprint_pop, :pprint_pop},
    :pprint_tab => {:pprint_tab, :pprint_tab},
    :pprint_tabular => {:pprint_tabular, :pprint_tabular},
    :formatter => {:formatter, :formatter},
    :do_symbols => {:do_symbols, :do_symbols},
    :do_external_symbols => {:do_external_symbols, :do_external_symbols},
    :do_all_symbols => {:do_all_symbols, :do_all_symbols},
    :with_package_iterator => {:with_package_iterator, :with_package_iterator},
    :find_all_symbols => {:find_all_symbols, :find_all_symbols},
    :logical_pathname => {:logical_pathname, :logical_pathname},
    :logical_pathname_p => {:logical_pathname_p, :logical_pathname_p},
    :logical_pathname_translations =>
      {:logical_pathname_translations, :logical_pathname_translations},
    :load_logical_pathname_translations =>
      {:load_logical_pathname_translations, :load_logical_pathname_translations},
    :translate_logical_pathname => {:translate_logical_pathname, :translate_logical_pathname},
    :translate_pathname => {:translate_pathname, :translate_pathname},
    :change_class => {:change_class, :change_class},
    :initialize_instance => {:initialize_instance, :initialize_instance},
    :reinitialize_instance => {:reinitialize_instance, :reinitialize_instance},
    :shared_initialize => {:shared_initialize, :shared_initialize},
    :make_instances_obsolete => {:make_instances_obsolete, :make_instances_obsolete},
    :update_instance_for_different_class =>
      {:update_instance_for_different_class, :update_instance_for_different_class},
    :update_instance_for_redefined_class =>
      {:update_instance_for_redefined_class, :update_instance_for_redefined_class},
    :make_load_form => {:make_load_form, :make_load_form},
    :make_load_form_saving_slots => {:make_load_form_saving_slots, :make_load_form_saving_slots},
    :find_method => {:find_method, :find_method},
    :remove_method => {:remove_method, :remove_method},
    :add_method => {:add_method, :add_method},
    :generic_function_methods => {:generic_function_methods, :generic_function_methods},
    :method_qualifiers => {:method_qualifiers, :method_qualifiers},
    :method_specializers => {:method_specializers, :method_specializers},
    :method_generic_function => {:method_generic_function, :method_generic_function},
    :method_function => {:method_function, :method_function},
    :generic_function_name => {:generic_function_name, :generic_function_name},
    :generic_function_lambda_list =>
      {:generic_function_lambda_list, :generic_function_lambda_list},
    :function_keywords => {:function_keywords, :function_keywords},
    :function_lambda_expression => {:function_lambda_expression, :function_lambda_expression},
    :type_of => {:type_of, :type_of},
    :constantp => {:constantp, :constantp},
    :compile_file_pathname => {:compile_file_pathname, :compile_file_pathname},
    :lisp_implementation_type => {:lisp_implementation_type, :lisp_implementation_type},
    :lisp_implementation_version => {:lisp_implementation_version, :lisp_implementation_version},
    :short_site_name => {:short_site_name, :short_site_name},
    :long_site_name => {:long_site_name, :long_site_name},
    :machine_type => {:machine_type, :machine_type},
    :machine_version => {:machine_version, :machine_version},
    :machine_instance => {:machine_instance, :machine_instance},
    :software_type => {:software_type, :software_type},
    :software_version => {:software_version, :software_version},
    :invoke_debugger => {:invoke_debugger, :invoke_debugger},
    :trace => {:trace, :trace},
    :untrace => {:untrace, :untrace},
    :step => {:step, :step},
    :disassemble => {:disassemble, :disassemble},
    :read_delimited_list => {:read_delimited_list, :read_delimited_list},
    :read_preserving_whitespace => {:read_preserving_whitespace, :read_preserving_whitespace},
    :print_object => {:print_object, :print_object},
    :describe_object => {:describe_object, :describe_object},
    :call_method => {:call_method, :call_method},
    :print_unreadable_object => {:print_unreadable_object, :print_unreadable_object},
    :print_not_readable_object => {:print_not_readable_object, :print_not_readable_object},
    :allocate_instance => {:allocate_instance, :allocate_instance},
    :copy_structure => {:copy_structure, :copy_structure},
    :compute_applicable_methods => {:compute_applicable_methods, :compute_applicable_methods},
    :float => {:float, :float},
    :hash_table_rehash_size => {:hash_table_rehash_size, :hash_table_rehash_size},
    :hash_table_rehash_threshold => {:hash_table_rehash_threshold, :hash_table_rehash_threshold},
    :hash_table_size => {:hash_table_size, :hash_table_size},
    :hash_table_test => {:hash_table_test, :hash_table_test},
    :hash_table_iterator => {:hash_table_iterator, :hash_table_iterator},
    :package_iterator => {:package_iterator, :package_iterator},
    :random_state_p => {:random_state_p, :random_state_p},
    :get_setf_expansion => {:get_setf_expansion, :get_setf_expansion},
    :break => {:break, :break},
    :dribble => {:dribble, :dribble},
    :ed => {:ed, :ed},
    :y_or_n_p => {:y_or_n_p, :y_or_n_p},
    :yes_or_no_p => {:yes_or_no_p, :yes_or_no_p},
    :ensure_generic_function => {:ensure_generic_function, :ensure_generic_function},
    :method_combination_error => {:method_combination_error, :method_combination_error},
    :invalid_method_error => {:invalid_method_error, :invalid_method_error},
    :no_applicable_method => {:no_applicable_method, :no_applicable_method},
    :no_next_method => {:no_next_method, :no_next_method},
    :slot_missing => {:slot_missing, :slot_missing},
    :slot_unbound => {:slot_unbound, :slot_unbound},
    :unbound_slot_instance => {:unbound_slot_instance, :unbound_slot_instance},

    # Internal helpers
    :_cl_set_char_update_seq_ => {:set_char_update_seq, :set_char_update_seq},
    :set_char_update_seq => {:set_char_update_seq, :set_char_update_seq},
    :_cl_set_aref_update_seq_ => {:set_aref_update_seq, :set_aref_update_seq},
    :set_aref_update_seq => {:set_aref_update_seq, :set_aref_update_seq},
    :_cl_set_elt_update_seq_ => {:set_elt_update_seq, :set_elt_update_seq},
    :set_elt_update_seq => {:set_elt_update_seq, :set_elt_update_seq},
    :_cl_set_subseq_update_seq_ => {:set_subseq_update_seq, :set_subseq_update_seq},
    :set_subseq_update_seq => {:set_subseq_update_seq, :set_subseq_update_seq}
  }

  @doc """
  Returns the list of defined built-in function atoms.
  """
  def builtins do
    @builtin_mappings
    |> Map.values()
    |> Enum.map(&elem(&1, 0))
    |> Enum.uniq()
  end

  @known_package_prefixes [
    "cl",
    "common-lisp",
    "common_lisp",
    "sb-cl",
    "sb_cl",
    "sb-thread",
    "sb_thread",
    "sb-ext",
    "sb_ext",
    "sb-posix",
    "sb_posix",
    "sb-sys",
    "sb_sys"
  ]

  @sb_thread_builtins MapSet.new([
                        :make_thread,
                        :join_thread,
                        :thread_alive_p,
                        :thread_p,
                        :current_thread,
                        :thread_name,
                        :list_all_threads,
                        :destroy_thread,
                        :thread_yield,
                        :make_mutex,
                        :mutex_p,
                        :grab_mutex,
                        :release_mutex,
                        :mutex_name,
                        :mutex_value,
                        :make_semaphore,
                        :semaphore_p,
                        :wait_on_semaphore,
                        :signal_semaphore
                      ])
  @sb_ext_builtins MapSet.new([
                     :quit,
                     :posix_getenv,
                     :run_program,
                     :process_exit_code,
                     :process_p,
                     :process_kill,
                     :process_wait,
                     :process_close,
                     :sb_ext_gc,
                     :bytes_consed_between_gcs,
                     :get_time_of_day
                   ])
  @sb_posix_builtins MapSet.new([:sb_posix_setenv, :sb_posix_unsetenv])

  @doc """
  Returns the canonicalized atom name for the given operator.
  """
  def canonical_name(name) when is_binary(name) do
    cache_key = {:"$exlisp_canonical_name$", name}

    case Process.get(cache_key, :not_cached) do
      :not_cached ->
        down_str = ExLisp.Symbol.downcase(name)

        result =
          case split_qualified_name(down_str) do
            [pkg, sym] when pkg in @known_package_prefixes ->
              lookup_mapping_name(sym)

            _ ->
              canonical_name(String.to_atom(down_str))
          end

        Process.put(cache_key, result)
        result

      result ->
        result
    end
  end

  def canonical_name(atom) when is_atom(atom) do
    case Map.get(@builtin_mappings, atom) do
      {canonical, _} ->
        {:ok, canonical}

      nil ->
        cache_key = {:"$exlisp_canonical_name$", atom}

        case Process.get(cache_key, :not_cached) do
          :not_cached ->
            str = ExLisp.Symbol.downcase(Atom.to_string(atom))

            result =
              case split_qualified_name(str) do
                [pkg, sym] when pkg in @known_package_prefixes ->
                  lookup_mapping_name(sym)

                _ ->
                  down_atom = String.to_atom(str)
                  norm_atom = str |> String.replace("-", "_") |> String.to_atom()

                  case Map.get(@builtin_mappings, down_atom) do
                    {canonical, _} ->
                      {:ok, canonical}

                    nil ->
                      case Map.get(@builtin_mappings, norm_atom) do
                        {canonical, _} -> {:ok, canonical}
                        nil -> :error
                      end
                  end
              end

            Process.put(cache_key, result)
            result

          result ->
            result
        end
    end
  end

  def canonical_name(_), do: :error

  defp split_qualified_name(name) do
    case :binary.matches(name, [".", ":", "::"]) do
      [] ->
        [name]

      [{index, length} | _] ->
        package = :binary.part(name, 0, index)

        symbol =
          :binary.part(name, index + length, byte_size(name) - index - length)
          |> String.trim_leading(":")

        [package, symbol]
    end
  end

  defp lookup_mapping_name(sym) do
    sym_atom = String.to_atom(sym)

    case Map.get(@builtin_mappings, sym_atom) do
      {canonical, _} ->
        {:ok, canonical}

      nil ->
        norm_atom = sym |> String.replace("-", "_") |> String.to_atom()

        case Map.get(@builtin_mappings, norm_atom) do
          {canonical, _} -> {:ok, canonical}
          nil -> :error
        end
    end
  end

  def visible_canonical_name(op) do
    current =
      try do
        ExLisp.Package.current_package()
      rescue
        _ -> "COMMON-LISP-USER"
      end

    cache_key = {:"$exlisp_visible_canonical$", op, current}

    case Process.get(cache_key, :not_cached) do
      :not_cached ->
        result =
          case canonical_name(op) do
            {:ok, canonical} ->
              if extension_builtin_visible?(op, canonical, current),
                do: {:ok, canonical},
                else: :error

            error ->
              error
          end

        Process.put(cache_key, result)
        result

      result ->
        result
    end
  end

  defp extension_builtin_visible?(op, canonical, current) do
    package =
      case :binary.match(to_string(op), [".", ":"]) do
        {index, _length} ->
          op
          |> to_string()
          |> :binary.part(0, index)
          |> String.replace("_", "-")
          |> String.upcase()

        :nomatch ->
          nil
      end

    cond do
      MapSet.member?(@sb_thread_builtins, canonical) ->
        package == "SB-THREAD" or (is_nil(package) and current == "SB-THREAD")

      MapSet.member?(@sb_ext_builtins, canonical) ->
        package == "SB-EXT" or (is_nil(package) and current == "SB-EXT")

      MapSet.member?(@sb_posix_builtins, canonical) ->
        package == "SB-POSIX" or (is_nil(package) and current == "SB-POSIX")

      true ->
        true
    end
  end

  @doc """
  Determines whether the given operator is a built-in function.
  Returns `{:ok, atom_name}` if it is a built-in function, `:error` otherwise.
  """
  def lookup({:id, _pos, [name]}) when is_binary(name) do
    lookup(name)
  end

  def lookup({:id, _pos, parts}) when is_list(parts) do
    str = Enum.join(parts, ".")

    case canonical_name(str) do
      {:ok, _} = res ->
        res

      :error ->
        colon_str = Enum.join(parts, ":")
        canonical_name(colon_str)
    end
  end

  def lookup(name) when is_binary(name) do
    canonical_name(name)
  end

  def lookup({:lit, atom}) when is_atom(atom) do
    lookup(atom)
  end

  def lookup(op) when is_atom(op) do
    canonical_name(op)
  end

  def lookup(_), do: :error

  @doc """
  Returns a boolean indicating whether the given operator is a built-in function.
  """
  def builtin?(op) do
    case lookup(op) do
      {:ok, _} -> true
      :error -> false
    end
  end

  def visible_builtin?(op) do
    case visible_canonical_name(op) do
      {:ok, _} -> true
      :error -> false
    end
  end

  @doc """
  Compiles a built-in function call to Erlang Abstract Format.
  Receives `compile_expr_fn` callback to compile argument expressions.
  """
  def compile(op, args, compile_expr_fn) when is_function(compile_expr_fn, 1) do
    norm_op =
      case lookup(op) do
        {:ok, canonical} ->
          canonical

        :error ->
          if is_atom(op), do: op, else: String.to_atom(to_string(op))
      end

    case norm_op do
      # Addition: (+ 1 2)
      :+ ->
        compiled_args = Enum.map(args, compile_expr_fn)
        compile_builtin_call(:add, compiled_args)

      # Subtraction: (- 5 2)
      :- ->
        case args do
          [] ->
            raise ArgumentError, "- requires at least 1 argument"

          _ ->
            compiled_args = Enum.map(args, compile_expr_fn)
            compile_builtin_call(:sub, compiled_args)
        end

      # Multiplication: (* 3 4)
      :* ->
        compiled_args = Enum.map(args, compile_expr_fn)
        compile_builtin_call(:mul, compiled_args)

      # Division: (/ 10 2)
      :/ ->
        case args do
          [] ->
            raise ArgumentError, "/ requires at least 1 argument"

          _ ->
            compiled_args = Enum.map(args, compile_expr_fn)
            compile_builtin_call(:divide, compiled_args)
        end

      # Cons cell creation: (cons 1 [2 3])
      :cons ->
        case args do
          [head, tail] ->
            {:call, 1, {:remote, 1, {:atom, 1, ExLisp.Builtins}, {:atom, 1, :cons}},
             [compile_expr_fn.(head), compile_expr_fn.(tail)]}

          _ ->
            raise ArgumentError, "cons requires exactly 2 arguments, got #{length(args)}"
        end

      # List creation: (list 1 2 3)
      :list ->
        compiled_args = Enum.map(args, compile_expr_fn)
        args_cons = ast_cons_list(compiled_args)

        {:call, 1, {:remote, 1, {:atom, 1, ExLisp.Builtins}, {:atom, 1, :list}}, [args_cons]}

      _ ->
        case Map.get(@builtin_mappings, norm_op) do
          nil ->
            raise "Unsupported builtin function: #{inspect(op)}"

          {_canonical, impl_name} ->
            compiled_args = Enum.map(args, compile_expr_fn)
            compile_builtin_call(impl_name, compiled_args)
        end
    end
  end

  defp compile_builtin_call(impl_name, compiled_args) do
    case {impl_name, compiled_args} do
      {:add, []} ->
        {:integer, 1, 0}

      {:add, [single]} ->
        single

      {:add, [a, b]} ->
        compile_inline_math_2(:+, :add_two, a, b)

      {:add, [a, b | rest]} ->
        Enum.reduce([b | rest], a, fn next_arg, acc ->
          compile_inline_math_2(:+, :add_two, acc, next_arg)
        end)

      {:sub, [single]} ->
        {:call, 1, {:remote, 1, {:atom, 1, ExLisp.Builtins}, {:atom, 1, :negate_num}}, [single]}

      {:sub, [a, b]} ->
        compile_inline_math_2(:-, :sub_two, a, b)

      {:sub, [a, b | rest]} ->
        Enum.reduce([b | rest], a, fn next_arg, acc ->
          compile_inline_math_2(:-, :sub_two, acc, next_arg)
        end)

      {:mul, []} ->
        {:integer, 1, 1}

      {:mul, [single]} ->
        single

      {:mul, [a, b]} ->
        compile_inline_math_2(:*, :mul_two, a, b)

      {:mul, [a, b | rest]} ->
        Enum.reduce([b | rest], a, fn next_arg, acc ->
          compile_inline_math_2(:*, :mul_two, acc, next_arg)
        end)

      {:divide, [single]} ->
        {:call, 1, {:remote, 1, {:atom, 1, ExLisp.Builtins}, {:atom, 1, :divide_two}},
         [{:integer, 1, 1}, single]}

      {:divide, [a, b]} ->
        {:call, 1, {:remote, 1, {:atom, 1, ExLisp.Builtins}, {:atom, 1, :divide_two}}, [a, b]}

      {:one_plus, [single]} ->
        compile_inline_math_2(:+, :add_two, single, {:integer, 1, 1})

      {:one_minus, [single]} ->
        compile_inline_math_2(:-, :sub_two, single, {:integer, 1, 1})

      {:car, [arg]} ->
        h_var = :"V_h_#{rem(System.unique_integer([:positive]), 500)}"
        other_var = :"V_other_#{rem(System.unique_integer([:positive]), 500)}"

        {:case, 1, arg,
         [
           {:clause, 1, [{:cons, 1, {:var, 1, h_var}, {:var, 1, :_}}], [], [{:var, 1, h_var}]},
           {:clause, 1, [{:atom, 1, nil}], [], [{:atom, 1, nil}]},
           {:clause, 1, [{nil, 1}], [], [{:atom, 1, nil}]},
           {:clause, 1, [{:var, 1, other_var}], [],
            [
              {:call, 1, {:remote, 1, {:atom, 1, ExLisp.Builtins}, {:atom, 1, :car}},
               [{:var, 1, other_var}]}
            ]}
         ]}

      {:cdr, [arg]} ->
        t_var = :"V_t_#{rem(System.unique_integer([:positive]), 500)}"
        other_var = :"V_other_#{rem(System.unique_integer([:positive]), 500)}"

        {:case, 1, arg,
         [
           {:clause, 1, [{:cons, 1, {:var, 1, :_}, {:var, 1, t_var}}], [], [{:var, 1, t_var}]},
           {:clause, 1, [{:atom, 1, nil}], [], [{:atom, 1, nil}]},
           {:clause, 1, [{nil, 1}], [], [{:atom, 1, nil}]},
           {:clause, 1, [{:var, 1, other_var}], [],
            [
              {:call, 1, {:remote, 1, {:atom, 1, ExLisp.Builtins}, {:atom, 1, :cdr}},
               [{:var, 1, other_var}]}
            ]}
         ]}

      {:listp, [arg]} ->
        {:case, 1, arg,
         [
           {:clause, 1, [{:cons, 1, {:var, 1, :_}, {:var, 1, :_}}], [], [{:atom, 1, :t}]},
           {:clause, 1, [{nil, 1}], [], [{:atom, 1, :t}]},
           {:clause, 1, [{:atom, 1, nil}], [], [{:atom, 1, :t}]},
           {:clause, 1, [{:var, 1, :_}], [], [{:atom, 1, nil}]}
         ]}

      {:numberp, [arg]} ->
        v = :"V_np_#{rem(System.unique_integer([:positive]), 500)}"

        {:case, 1, arg,
         [
           {:clause, 1, [{:var, 1, v}], [[{:call, 1, {:atom, 1, :is_number}, [{:var, 1, v}]}]],
            [{:atom, 1, :t}]},
           {:clause, 1, [{:var, 1, :_}], [], [{:atom, 1, nil}]}
         ]}

      {:integerp, [arg]} ->
        v = :"V_ip_#{rem(System.unique_integer([:positive]), 500)}"

        {:case, 1, arg,
         [
           {:clause, 1, [{:var, 1, v}], [[{:call, 1, {:atom, 1, :is_integer}, [{:var, 1, v}]}]],
            [{:atom, 1, :t}]},
           {:clause, 1, [{:var, 1, :_}], [], [{:atom, 1, nil}]}
         ]}

      {:floatp, [arg]} ->
        v = :"V_fp_#{rem(System.unique_integer([:positive]), 500)}"

        {:case, 1, arg,
         [
           {:clause, 1, [{:var, 1, v}], [[{:call, 1, {:atom, 1, :is_float}, [{:var, 1, v}]}]],
            [{:atom, 1, :t}]},
           {:clause, 1, [{:var, 1, :_}], [], [{:atom, 1, nil}]}
         ]}

      {:stringp, [arg]} ->
        v = :"V_sp_#{rem(System.unique_integer([:positive]), 500)}"

        {:case, 1, arg,
         [
           {:clause, 1, [{:var, 1, v}], [[{:call, 1, {:atom, 1, :is_binary}, [{:var, 1, v}]}]],
            [{:atom, 1, :t}]},
           {:clause, 1, [{:var, 1, :_}], [], [{:atom, 1, nil}]}
         ]}

      {:symbolp, [arg]} ->
        v = :"V_symp_#{rem(System.unique_integer([:positive]), 500)}"

        {:case, 1, arg,
         [
           {:clause, 1, [{:var, 1, v}], [[{:call, 1, {:atom, 1, :is_atom}, [{:var, 1, v}]}]],
            [{:atom, 1, :t}]},
           {:clause, 1, [{:var, 1, :_}], [], [{:atom, 1, nil}]}
         ]}

      {:identity, [arg]} ->
        arg

      {:num_lte, [a, b]} ->
        compile_inline_cmp_2(:"=<", :num_lte_two, a, b)

      {:num_lt, [a, b]} ->
        compile_inline_cmp_2(:<, :num_lt_two, a, b)

      {:num_gte, [a, b]} ->
        compile_inline_cmp_2(:>=, :num_gte_two, a, b)

      {:num_gt, [a, b]} ->
        compile_inline_cmp_2(:>, :num_gt_two, a, b)

      {:num_eq, [a, b]} ->
        compile_inline_cmp_2(:==, :num_eq_two, a, b)

      {:num_neq, [a, b]} ->
        compile_inline_cmp_2(:"/=", :num_neq_two, a, b)

      {:eq, [a, b]} ->
        {:call, 1, {:remote, 1, {:atom, 1, ExLisp.Builtins}, {:atom, 1, :eq}}, [a, b]}

      {:eql, [a, b]} ->
        {:call, 1, {:remote, 1, {:atom, 1, ExLisp.Builtins}, {:atom, 1, :eql}}, [a, b]}

      {:aref, [arr, idx]} ->
        {:call, 1, {:remote, 1, {:atom, 1, ExLisp.Builtins}, {:atom, 1, :aref}}, [arr, idx]}

      {:svref, [arr, idx]} ->
        {:call, 1, {:remote, 1, {:atom, 1, ExLisp.Builtins}, {:atom, 1, :svref}}, [arr, idx]}

      {:mapcar, [f, l]} ->
        {:call, 1, {:remote, 1, {:atom, 1, ExLisp.Builtins}, {:atom, 1, :mapcar}}, [f, l]}

      _ ->
        do_compile_builtin_call(impl_name, compiled_args)
    end
  end

  defp compile_inline_math_2(op, fallback_fn, a, b) do
    v1 = :"V_math1_#{rem(System.unique_integer([:positive]), 500)}"
    v2 = :"V_math2_#{rem(System.unique_integer([:positive]), 500)}"

    {:case, 1, a,
     [
       {:clause, 1, [{:var, 1, v1}], [[{:call, 1, {:atom, 1, :is_integer}, [{:var, 1, v1}]}]],
        [
          {:case, 1, b,
           [
             {:clause, 1, [{:var, 1, v2}],
              [[{:call, 1, {:atom, 1, :is_integer}, [{:var, 1, v2}]}]],
              [{:op, 1, op, {:var, 1, v1}, {:var, 1, v2}}]},
             {:clause, 1, [{:var, 1, v2}], [],
              [
                {:call, 1, {:remote, 1, {:atom, 1, ExLisp.Builtins}, {:atom, 1, fallback_fn}},
                 [{:var, 1, v1}, {:var, 1, v2}]}
              ]}
           ]}
        ]},
       {:clause, 1, [{:var, 1, v1}], [[{:call, 1, {:atom, 1, :is_float}, [{:var, 1, v1}]}]],
        [
          {:case, 1, b,
           [
             {:clause, 1, [{:var, 1, v2}], [[{:call, 1, {:atom, 1, :is_float}, [{:var, 1, v2}]}]],
              [{:op, 1, op, {:var, 1, v1}, {:var, 1, v2}}]},
             {:clause, 1, [{:var, 1, v2}], [],
              [
                {:call, 1, {:remote, 1, {:atom, 1, ExLisp.Builtins}, {:atom, 1, fallback_fn}},
                 [{:var, 1, v1}, {:var, 1, v2}]}
              ]}
           ]}
        ]},
       {:clause, 1, [{:var, 1, v1}], [],
        [
          {:call, 1, {:remote, 1, {:atom, 1, ExLisp.Builtins}, {:atom, 1, fallback_fn}},
           [{:var, 1, v1}, b]}
        ]}
     ]}
  end

  defp compile_inline_cmp_2(op, fallback_fn, a, b) do
    v1 = :"V_cmp1_#{rem(System.unique_integer([:positive]), 500)}"
    v2 = :"V_cmp2_#{rem(System.unique_integer([:positive]), 500)}"

    {:case, 1, a,
     [
       {:clause, 1, [{:var, 1, v1}], [[{:call, 1, {:atom, 1, :is_integer}, [{:var, 1, v1}]}]],
        [
          {:case, 1, b,
           [
             {:clause, 1, [{:var, 1, v2}],
              [[{:call, 1, {:atom, 1, :is_integer}, [{:var, 1, v2}]}]],
              [
                {:case, 1, {:op, 1, op, {:var, 1, v1}, {:var, 1, v2}},
                 [
                   {:clause, 1, [{:atom, 1, true}], [], [{:atom, 1, :t}]},
                   {:clause, 1, [{:atom, 1, false}], [], [{:atom, 1, nil}]}
                 ]}
              ]},
             {:clause, 1, [{:var, 1, v2}], [],
              [
                {:call, 1, {:remote, 1, {:atom, 1, ExLisp.Builtins}, {:atom, 1, fallback_fn}},
                 [{:var, 1, v1}, {:var, 1, v2}]}
              ]}
           ]}
        ]},
       {:clause, 1, [{:var, 1, v1}], [[{:call, 1, {:atom, 1, :is_float}, [{:var, 1, v1}]}]],
        [
          {:case, 1, b,
           [
             {:clause, 1, [{:var, 1, v2}], [[{:call, 1, {:atom, 1, :is_float}, [{:var, 1, v2}]}]],
              [
                {:case, 1, {:op, 1, op, {:var, 1, v1}, {:var, 1, v2}},
                 [
                   {:clause, 1, [{:atom, 1, true}], [], [{:atom, 1, :t}]},
                   {:clause, 1, [{:atom, 1, false}], [], [{:atom, 1, nil}]}
                 ]}
              ]},
             {:clause, 1, [{:var, 1, v2}], [],
              [
                {:call, 1, {:remote, 1, {:atom, 1, ExLisp.Builtins}, {:atom, 1, fallback_fn}},
                 [{:var, 1, v1}, {:var, 1, v2}]}
              ]}
           ]}
        ]},
       {:clause, 1, [{:var, 1, v1}], [],
        [
          {:call, 1, {:remote, 1, {:atom, 1, ExLisp.Builtins}, {:atom, 1, fallback_fn}},
           [{:var, 1, v1}, b]}
        ]}
     ]}
  end

  defp do_compile_builtin_call(impl_name, compiled_args) do
    case impl_name do
      name
      when name in [
             :add,
             :sub,
             :mul,
             :divide,
             :num_eq,
             :num_neq,
             :num_lt,
             :num_lte,
             :num_gt,
             :num_gte,
             :min,
             :max,
             :gcd,
             :lcm,
             :append,
             :nconc,
             :list,
             :list_star,
             :open,
             :read,
             :read_from_string,
             :read_line,
             :read_char,
             :peek_char,
             :write,
             :make_hash_table,
             :make_array,
             :make_array_from_contents,
             :adjust_array,
             :coerce,
             :complex,
             :vector,
             :aref,
             :row_major_aref,
             :array_in_bounds_p,
             :bit_and,
             :bit_ior,
             :bit_xor,
             :bit_eqv,
             :bit_nand,
             :bit_nor,
             :bit_andc1,
             :bit_andc2,
             :bit_orc1,
             :bit_orc2,
             :bit_not,
             :make_instance,
             :call_next_method,
             :warn,
             :cerror,
             :gensym,
             :gentemp,
             :make_symbol,
             :copy_symbol,
             :special_operator_p,
             :defpackage,
             :in_package,
             :find_package,
             :logand,
             :logior,
             :logxor,
             :logeqv,
             :r,
             :v,
             :append,
             :values,
             :map,
             :every,
             :some,
             :notany,
             :notevery,
             :position,
             :position_if,
             :position_if_not,
             :find,
             :find_if,
             :find_if_not,
             :count,
             :count_if,
             :count_if_not,
             :string_upcase,
             :string_downcase,
             :string_capitalize,
             :nstring_upcase,
             :nstring_downcase,
             :nstring_capitalize,
             :string_trim,
             :string_left_trim,
             :string_right_trim,
             :array_has_fill_pointer_p,
             :adjustable_array_p,
             :remove,
             :remove_if,
             :remove_if_not,
             :remove_duplicates,
             :delete_duplicates,
             :substitute,
             :substitute_if,
             :substitute_if_not,
             :mismatch,
             :fill,
             :replace,
             :char_eq,
             :char_neq,
             :char_lt,
             :char_lte,
             :char_gt,
             :char_gte,
             :char_equal,
             :char_not_equal,
             :char_lessp,
             :char_greaterp,
             :char_not_greaterp,
             :char_not_lessp,
             :string_not_greaterp,
             :string_not_lessp,
             :string_eq,
             :string_neq,
             :string_lt,
             :string_lte,
             :string_gt,
             :string_gte,
             :string_equal,
             :string_not_equal,
             :string_lessp,
             :string_greaterp,
             :union,
             :nunion,
             :intersection,
             :nintersection,
             :set_difference,
             :nset_difference,
             :set_exclusive_or,
             :nset_exclusive_or,
             :subsetp,
             :member,
             :member_if,
             :member_if_not,
             :assoc,
             :assoc_if,
             :assoc_if_not,
             :rassoc,
             :rassoc_if,
             :rassoc_if_not,
             :adjoin,
             :subst,
             :nsubst,
             :subst_if,
             :nsubst_if,
             :subst_if_not,
             :nsubst_if_not,
             :sublis,
             :nsublis,
             :tree_equal,
             :pairlis,
             :copy_list,
             :copy_alist,
             :copy_tree,
             :revappend,
             :nreconc,
             :tailp,
             :ldiff,
             :last,
             :butlast,
             :nbutlast,
             :getf,
             :remf,
             :get_properties,
             :mapcan,
             :maplist,
             :mapl,
             :mapcon,
             :make_list,
             :make_sequence,
             :concatenate,
             :search,
             :map_into,
             :map,
             :reduce,
             :merge,
             :sort,
             :stable_sort,
             :delete,
             :delete_if,
             :delete_if_not,
             :nsubstitute,
             :nsubstitute_if,
             :nsubstitute_if_not,
             :subseq,
             :array_row_major_index,
             :compile,
             :error,
             :warn,
             :cerror,
             :signal,
             :make_condition,
             :constantly,
             :cerror,
             :find_restart,
             :compute_restarts,
             :invoke_restart,
             :invoke_restart_interactively,
             :abort,
             :continue,
             :muffle_warning,
             :store_value,
             :use_value,
             :export,
             :unexport,
             :use_package,
             :unuse_package,
             :shadow,
             :shadowing_import,
             :import,
             :make_package,
             :delete_package,
             :rename_package,
             :intern,
             :find_symbol,
             :unintern,
             :fill_pointer,
             :symbol_package,
             :provide,
             :require,
             :parse_integer,
             :make_string,
             :make_string_output_stream,
             :make_string_input_stream,
             :get_output_stream_string,
             :make_broadcast_stream,
             :broadcast_stream_streams,
             :make_concatenated_stream,
             :concatenated_stream_streams,
             :make_two_way_stream,
             :two_way_stream_input_stream,
             :two_way_stream_output_stream,
             :make_echo_stream,
             :echo_stream_input_stream,
             :echo_stream_output_stream,
             :make_synonym_stream,
             :synonym_stream_symbol,
             :streamp,
             :open_stream_p,
             :input_stream_p,
             :output_stream_p,
             :interactive_stream_p,
             :stream_element_type,
             :read_sequence,
             :write_sequence,
             :write_string,
             :write_line,
             :write_char,
             :unread_char,
             :file_position,
             :file_length,
             :pathname,
             :pathnamep,
             :make_pathname,
             :pathname_host,
             :pathname_device,
             :pathname_directory,
             :pathname_name,
             :pathname_type,
             :pathname_version,
             :namestring,
             :file_namestring,
             :directory_namestring,
             :host_namestring,
             :enough_namestring,
             :parse_namestring,
             :merge_pathnames,
             :truename,
             :probe_file,
             :file_author,
             :file_write_date,
             :directory,
             :user_homedir_pathname,
             :wild_pathname_p,
             :pathname_match_p,
             :quickload,
             :system_apropos,
             :where_is_system,
             :hex_install,
             :hex_search,
             :hex_info,
             :hex_where_is_package,
             :quit,
             :readtablep,
             :copy_readtable,
             :set_macro_character,
             :get_macro_character,
             :make_dispatch_macro_character,
             :set_dispatch_macro_character,
             :get_dispatch_macro_character,
             :set_syntax_from_char,
             :readtable_case,
             :make_thread,
             :join_thread,
             :thread_alive_p,
             :current_thread,
             :thread_name,
             :list_all_threads,
             :destroy_thread,
             :thread_yield,
             :make_mutex,
             :grab_mutex,
             :release_mutex,
             :mutex_name,
             :mutex_value,
             :make_semaphore,
             :wait_on_semaphore,
             :signal_semaphore,
             :posix_getenv,
             :run_program,
             :process_exit_code,
             :process_p,
             :process_alive_p,
             :process_kill,
             :process_wait,
             :process_close,
             :sb_ext_gc,
             :bytes_consed_between_gcs,
             :get_time_of_day,
             :sb_posix_setenv,
             :sb_posix_unsetenv,
             :coerce,
             :type_error_datum,
             :type_error_expected_type,
             :cell_error_name,
             :unbound_variable_name,
             :undefined_function_name,
             :stream_error_stream,
             :file_error_pathname,
             :package_error_package,
             :arithmetic_error_operation,
             :arithmetic_error_operands,
             :simple_condition_format_control,
             :simple_condition_format_arguments,
             :upgraded_array_element_type,
             :upgraded_complex_part_type
           ] ->
        args_cons = ast_cons_list(compiled_args)

        {:call, 1, {:remote, 1, {:atom, 1, ExLisp.Builtins}, {:atom, 1, impl_name}}, [args_cons]}

      :mapcar ->
        case compiled_args do
          [fn_arg, list_arg] ->
            {:call, 1, {:remote, 1, {:atom, 1, ExLisp.Builtins}, {:atom, 1, :mapcar}},
             [fn_arg, list_arg]}

          [fn_arg | rest_lists] ->
            lists_cons = ast_cons_list(rest_lists)

            {:call, 1, {:remote, 1, {:atom, 1, ExLisp.Builtins}, {:atom, 1, :mapcar}},
             [fn_arg, lists_cons]}

          _ ->
            raise ArgumentError, "mapcar requires at least 2 arguments"
        end

      :mapc ->
        case compiled_args do
          [fn_arg, list_arg] ->
            {:call, 1, {:remote, 1, {:atom, 1, ExLisp.Builtins}, {:atom, 1, :mapc}},
             [fn_arg, list_arg]}

          [fn_arg | rest_lists] ->
            lists_cons = ast_cons_list(rest_lists)

            {:call, 1, {:remote, 1, {:atom, 1, ExLisp.Builtins}, {:atom, 1, :mapc}},
             [fn_arg, lists_cons]}

          _ ->
            raise ArgumentError, "mapc requires at least 2 arguments"
        end

      :format ->
        case compiled_args do
          [dest, fmt | rest] ->
            rest_cons = ast_cons_list(rest)

            {:call, 1, {:remote, 1, {:atom, 1, ExLisp.Builtins}, {:atom, 1, :format}},
             [dest, fmt, rest_cons]}

          _ ->
            raise ArgumentError, "format requires at least 2 arguments"
        end

      :funcall ->
        case compiled_args do
          [fn_arg | rest_args] ->
            args_cons = ast_cons_list(rest_args)

            {:call, 1, {:remote, 1, {:atom, 1, ExLisp.Builtins}, {:atom, 1, :funcall}},
             [fn_arg, args_cons]}

          _ ->
            raise ArgumentError, "funcall requires at least 1 argument"
        end

      :apply ->
        case compiled_args do
          [fn_arg | rest_args] ->
            args_cons = ast_cons_list(rest_args)

            {:call, 1, {:remote, 1, {:atom, 1, ExLisp.Builtins}, {:atom, 1, :apply}},
             [fn_arg, args_cons]}

          _ ->
            raise ArgumentError, "apply requires at least 1 argument"
        end

      _ ->
        {:call, 1, {:remote, 1, {:atom, 1, ExLisp.Builtins}, {:atom, 1, impl_name}},
         compiled_args}
    end
  end

  defp ast_cons_list(list, tail \\ {nil, 1}) do
    Enum.reduce(Enum.reverse(list), tail, fn elem, acc ->
      {:cons, 1, elem, acc}
    end)
  end
end
