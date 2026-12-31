package io.github.albatros46.loans.web;

import io.github.albatros46.loans.domain.Book;
import io.github.albatros46.loans.domain.Loan;
import io.github.albatros46.loans.service.BookService;
import io.github.albatros46.loans.service.LoanService;
import jakarta.validation.Valid;
import java.net.URI;
import java.util.List;
import org.springframework.http.ResponseEntity;
import org.springframework.web.bind.annotation.*;

@RestController
@RequestMapping("/books")
public class BookController {

    private final BookService books;
    private final LoanService loans;

    public BookController(BookService books, LoanService loans) {
        this.books = books;
        this.loans = loans;
    }

    @PostMapping
    public ResponseEntity<BookResponse> create(@Valid @RequestBody CreateBookRequest request) {
        Book book = books.create(request.isbn(), request.title(), request.author());
        return ResponseEntity.created(URI.create("/books/" + book.getId())).body(BookResponse.from(book));
    }

    @GetMapping
    public List<BookResponse> search(@RequestParam(name = "query", required = false, defaultValue = "") String query) {
        return books.search(query).stream().map(BookResponse::from).toList();
    }

    @GetMapping("/{id}")
    public BookResponse get(@PathVariable Long id) {
        return BookResponse.from(books.get(id));
    }

    @PostMapping("/{id}/loans")
    public ResponseEntity<LoanResponse> lend(@PathVariable Long id, @Valid @RequestBody LendBookRequest request) {
        Loan loan = loans.lend(id, request.memberEmail());
        return ResponseEntity.created(URI.create("/loans/" + loan.getId())).body(LoanResponse.from(loan));
    }
}
