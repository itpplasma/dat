module dat_tree
    !! Stores a directory in a store of fx and restores it.
    use dat_system, only: is_link
    use fortstd_system, only: file_is_program
    use fx_immutable_batch, only: immutable_batch_t, immutable_batch_begin, &
        immutable_batch_put_file, immutable_batch_commit, immutable_batch_end
    use fx_immutable_store, only: immutable_store_t, immutable_store_init, &
        immutable_store_hash_file, immutable_store_put_blob, &
        immutable_tree_entry_t, IMMUTABLE_OK, IMMUTABLE_IO_ERROR, &
        IMMUTABLE_INVALID, &
        IMMUTABLE_BLOB, IMMUTABLE_TREE, IMMUTABLE_MATERIALIZE_AUTO
    use fx_immutable_tree, only: immutable_store_put_tree, &
        immutable_store_materialize_tree
    use fx_proc, only: proc_scan_dirs, proc_scan_files
    implicit none
    private

    integer, parameter :: HASH_LEN = 64
    integer, parameter :: MODE_FILE = int(o'644')
    integer, parameter :: MODE_PROGRAM = int(o'755')
    character(len=*), parameter :: OWN_DIRECTORY = '.dat'

    public :: tree_store, tree_restore

contains

    !! Store every file below dir except directories named .dat, where dat keeps
    !! its own data. Any file that cannot be stored is an error.
    subroutine tree_store(store_root, dir, tree_id, n_files, error)
        character(len=*), intent(in) :: store_root, dir
        character(len=HASH_LEN), intent(out) :: tree_id
        integer, intent(out) :: n_files
        character(len=:), allocatable, intent(out) :: error
        type(immutable_store_t) :: store
        type(immutable_batch_t) :: batch
        character(len=:), allocatable :: files(:), dirs(:)
        character(len=HASH_LEN), allocatable :: file_ids(:)
        integer :: i, ierr, n_dirs

        tree_id = ''
        error = ''
        n_files = 0
        call proc_scan_dirs(dir, dirs, n_dirs, ierr)
        if (ierr == 0) call proc_scan_files(dir, files, n_files, ierr)
        if (ierr /= 0) then
            error = 'cannot read all of '//dir//' (a broken link or a missing '// &
                'permission)'
            return
        end if
        call drop_own(dir, dirs, n_dirs)
        call drop_own(dir, files, n_files)
        do i = 1, n_dirs
            if (trim(dirs(i)) == dir) cycle
            if (.not. is_link(trim(dirs(i)))) cycle
            error = 'linked directory '//trim(dirs(i))//' cannot be stored. '// &
                'Replace the link by a copy or remove it'
            return
        end do

        call immutable_store_init(store, store_root, ierr)
        if (ierr /= IMMUTABLE_OK) then
            error = 'cannot open the store '//store_root
            return
        end if
        call immutable_batch_begin(store, batch, ierr)
        if (ierr /= IMMUTABLE_OK) then
            error = 'cannot write to the store '//store_root
            return
        end if
        allocate (file_ids(n_files))
        do i = 1, n_files
            call store_file(store, batch, trim(files(i)), file_ids(i), error)
            if (len(error) > 0) exit
        end do
        if (len(error) == 0) then
            call immutable_batch_commit(store, batch, ierr)
            if (ierr /= IMMUTABLE_OK) error = 'cannot write to the store '//store_root
        end if
        if (len(error) == 0) call store_directories(store, batch, dirs, n_dirs, &
            files, file_ids, tree_id, error)
        call immutable_batch_end(batch)
    end subroutine tree_store

    subroutine store_file(store, batch, path, id, error)
        type(immutable_store_t), intent(in) :: store
        type(immutable_batch_t), intent(inout) :: batch
        character(len=*), intent(in) :: path
        character(len=HASH_LEN), intent(out) :: id
        character(len=:), allocatable, intent(out) :: error
        integer :: ierr

        error = ''
        call immutable_store_hash_file(path, id, ierr)
        if (ierr /= IMMUTABLE_OK) then
            error = 'cannot read '//path
            return
        end if
        ! The batch does not follow links. A linked file is stored by content.
        if (is_link(path)) then
            call immutable_store_put_blob(store, path, id, ierr)
        else
            call immutable_batch_put_file(store, batch, path, id, ierr)
        end if
        if (ierr == IMMUTABLE_INVALID) then
            error = path//' changed while it was stored. Push after the program ended'
        else if (ierr /= IMMUTABLE_OK) then
            error = 'cannot write '//path//' to the store '//trim(store%root_dir)
        end if
    end subroutine store_file

    !! Directories refer to their entries by hash, so the deepest come first.
    subroutine store_directories(store, batch, dirs, n_dirs, files, file_ids, &
            tree_id, error)
        type(immutable_store_t), intent(in) :: store
        type(immutable_batch_t), intent(in) :: batch
        integer, intent(in) :: n_dirs
        character(len=*), intent(in) :: dirs(:), files(:)
        character(len=HASH_LEN), intent(in) :: file_ids(:)
        character(len=HASH_LEN), intent(out) :: tree_id
        character(len=:), allocatable, intent(out) :: error
        type(immutable_tree_entry_t), allocatable :: entries(:)
        character(len=HASH_LEN), allocatable :: dir_ids(:)
        integer :: i, j, n, level, deepest, ierr

        error = ''
        tree_id = ''
        allocate (dir_ids(n_dirs))
        dir_ids = ''
        deepest = 0
        do i = 1, n_dirs
            deepest = max(deepest, slashes(dirs(i)))
        end do
        do level = deepest, 0, -1
            do i = 1, n_dirs
                if (slashes(dirs(i)) /= level) cycle
                n = 0
                do j = 1, n_dirs
                    if (is_child(dirs(j), dirs(i))) n = n + 1
                end do
                do j = 1, size(file_ids)
                    if (is_child(files(j), dirs(i))) n = n + 1
                end do
                allocate (entries(n))
                n = 0
                do j = 1, n_dirs
                    if (.not. is_child(dirs(j), dirs(i))) cycle
                    n = n + 1
                    entries(n) = tree_entry(dirs(j), dir_ids(j), IMMUTABLE_TREE, &
                        MODE_PROGRAM)
                end do
                do j = 1, size(file_ids)
                    if (.not. is_child(files(j), dirs(i))) cycle
                    n = n + 1
                    entries(n) = tree_entry(files(j), file_ids(j), &
                        IMMUTABLE_BLOB, merge(MODE_PROGRAM, MODE_FILE, &
                        file_is_program(trim(files(j)))))
                end do
                call immutable_store_put_tree(store, entries, dir_ids(i), ierr, &
                    batch)
                deallocate (entries)
                if (ierr /= IMMUTABLE_OK) then
                    error = 'cannot store the directory '//trim(dirs(i))
                    return
                end if
                tree_id = dir_ids(i)
            end do
        end do
    end subroutine store_directories

    function tree_entry(path, id, kind, mode) result(entry)
        character(len=*), intent(in) :: path, id
        integer, intent(in) :: kind, mode
        type(immutable_tree_entry_t) :: entry

        entry%path = trim(path(index(path, '/', back=.true.) + 1:))
        entry%role = 'data'
        entry%object_id = id
        entry%kind = kind
        entry%mode = mode
    end function tree_entry

    !! Restore a directory as dest, which must not exist yet. fx checks every
    !! hash and publishes dest only when it is complete.
    subroutine tree_restore(store_root, tree_id, dest, error)
        character(len=*), intent(in) :: store_root, tree_id, dest
        character(len=:), allocatable, intent(out) :: error
        type(immutable_store_t) :: store
        integer :: ierr
        logical :: used_clone

        error = ''
        call immutable_store_init(store, store_root, ierr)
        if (ierr == IMMUTABLE_OK) call immutable_store_materialize_tree(store, &
            tree_id, dest, IMMUTABLE_MATERIALIZE_AUTO, used_clone, ierr)
        if (ierr == IMMUTABLE_OK) return
        if (ierr == IMMUTABLE_IO_ERROR) then
            error = 'cannot write '//dest//' or read the store '//store_root
        else
            error = 'a file is missing or damaged in the store '//store_root
        end if
    end subroutine tree_restore

    subroutine drop_own(dir, paths, n)
        character(len=*), intent(in) :: dir
        character(len=*), intent(inout) :: paths(:)
        integer, intent(inout) :: n
        integer :: i, kept

        kept = 0
        do i = 1, n
            if (index(trim(paths(i)(len(dir) + 1:))//'/', &
                '/'//OWN_DIRECTORY//'/') > 0) cycle
            kept = kept + 1
            paths(kept) = paths(i)
        end do
        n = kept
    end subroutine drop_own

    pure integer function slashes(path)
        character(len=*), intent(in) :: path
        integer :: i

        slashes = 0
        do i = 1, len_trim(path)
            if (path(i:i) == '/') slashes = slashes + 1
        end do
    end function slashes

    pure logical function is_child(path, dir)
        character(len=*), intent(in) :: path, dir
        integer :: cut

        cut = index(path, '/', back=.true.)
        is_child = .false.
        if (cut > 0) is_child = path(:cut - 1) == dir
    end function is_child

end module dat_tree
